import Foundation

/// Outcome of evaluating whether a covered `WKWebView` is ready to fade in.
public enum RevealDecision: Sendable, Equatable {
    /// Reveal immediately (ready, auth/signed-out, Full X, non-minimal route, or error).
    case revealNow(reason: String)
    /// Minimal `/home` has tweets, Hide Composer is on, and no composer has been tagged yet:
    /// wait a short grace window in case the composer mounts immediately after tweets.
    case waitWithComposerGrace
    /// Stay covered while waiting for minimal layout/feed readiness or safety cap.
    case keepCovered
}

/// Pure decision table for `RevealGate` readiness checks.
public enum RevealReadiness {
    public static func decide(
        state: MinimalXPageState,
        currentURL: URL?,
        minimalModeEnabled: Bool,
        hideComposer: Bool
    ) -> RevealDecision {
        if !minimalModeEnabled {
            return .revealNow(reason: "minimalDisabled")
        }

        if state.authOrChallengeDetected {
            return .revealNow(reason: "authOrChallenge")
        }

        let effectiveURL = currentURL ?? URL(string: state.url)
        let routeKind = effectiveURL.map(XURLPolicy.classify)
        switch routeKind {
        case .minimalHome, .minimalThread, .minimalBrowse, .overlayOnX:
            break
        case .authOrChallenge, .standardX, .external, .blocked, .none:
            return .revealNow(reason: "nonMinimalRoute")
        }

        switch state.reason {
        case .userDisabled, .disallowedRoute, .authOrChallengeDetected, .notLoggedIn, .missingPrimaryColumn, .unknown:
            return .revealNow(reason: "definite-\(state.reason.rawValue)")
        case .pending:
            return .keepCovered
        case .active:
            if routeKind == .minimalHome {
                if !hideComposer || state.composerHidden {
                    return .revealNow(reason: "homeReady")
                }
                if state.tweetCount > 0 {
                    return .waitWithComposerGrace
                }
                return .keepCovered
            }
            return .revealNow(reason: "browseReady")
        }
    }
}

/// Coordinates covering `WKWebView` during cold starts and reloads (`⌘R`, pull-to-refresh,
/// appearance reload, Clear Local Session) so hidden chrome and the home composer never flash
/// before disappearing. Ignores stale telemetry from the previous document via `documentID`.
@MainActor
public final class RevealGate {
    public let capAfterCommit: TimeInterval
    public let absoluteCap: TimeInterval
    public let composerGrace: TimeInterval

    public private(set) var isContentCovered: Bool
    public private(set) var isArmedForNextCommit: Bool = false
    public private(set) var generation: UInt64 = 0
    public private(set) var loadGeneration: UInt64 = 0
    public private(set) var staleDocumentID: String?
    public private(set) var staleDocumentIDs: Set<String> = []
    public private(set) var lastObservedDocumentID: String?
    public private(set) var lastRevealReason: String = ""

    /// Invoked whenever `isContentCovered` changes (`(covered, reason)`).
    public var onRevealChange: ((Bool, String) -> Void)?

    private var seenDocumentIDs: Set<String> = []
    private var commitCapTask: Task<Void, Never>?
    private var absoluteCapTask: Task<Void, Never>?
    private var composerGraceTask: Task<Void, Never>?

    public init(
        startCovered: Bool = true,
        capAfterCommit: TimeInterval = 2.5,
        absoluteCap: TimeInterval = 4.0,
        composerGrace: TimeInterval = 0.25
    ) {
        self.isContentCovered = startCovered
        self.capAfterCommit = capAfterCommit
        self.absoluteCap = absoluteCap
        self.composerGrace = composerGrace
    }

    /// Starts the cold-launch safety cap while already covered.
    public func startColdLoad() {
        loadGeneration &+= 1
        generation &+= 1
        cancelTimers()
        setCovered(true, reason: "coldStart")
        scheduleAbsoluteCap(forLoad: loadGeneration)
    }

    /// Arms a reload or navigation to cover at `didCommit`, keeping the old page visible
    /// while the network request is in flight.
    public func armForLoad() {
        isArmedForNextCommit = true
        loadGeneration &+= 1
        generation &+= 1
        cancelTimers()
        scheduleAbsoluteCap(forLoad: loadGeneration)
    }

    /// Called at `WKNavigationDelegate.webView(_:didCommit:)`.
    public func handleDidCommit() {
        guard isArmedForNextCommit || isContentCovered else {
            return
        }
        isArmedForNextCommit = false
        staleDocumentIDs.formUnion(seenDocumentIDs)
        staleDocumentID = lastObservedDocumentID
        generation &+= 1
        let gen = generation
        cancelComposerGrace()
        commitCapTask?.cancel()
        setCovered(true, reason: "didCommit")
        scheduleCommitCap(for: gen)
        if absoluteCapTask == nil {
            loadGeneration &+= 1
            scheduleAbsoluteCap(forLoad: loadGeneration)
        }
    }

    /// Evaluates an incoming `MinimalXPageState`. Returns true if this call revealed the page.
    @discardableResult
    public func handlePageState(
        _ state: MinimalXPageState,
        currentURL: URL?,
        minimalModeEnabled: Bool,
        hideComposer: Bool
    ) -> Bool {
        if !state.documentID.isEmpty {
            if staleDocumentIDs.contains(state.documentID) {
                return false
            }
            seenDocumentIDs.insert(state.documentID)
            lastObservedDocumentID = state.documentID
        }

        guard isContentCovered else {
            return false
        }

        let decision = RevealReadiness.decide(
            state: state,
            currentURL: currentURL,
            minimalModeEnabled: minimalModeEnabled,
            hideComposer: hideComposer
        )

        switch decision {
        case .revealNow(let reason):
            revealImmediately(reason: reason)
            return true
        case .waitWithComposerGrace:
            scheduleComposerGraceIfNeeded(for: generation)
            return false
        case .keepCovered:
            return false
        }
    }

    /// Reveals immediately (for errors, non-minimal switch, or safety cap expiry).
    public func revealImmediately(reason: String) {
        isArmedForNextCommit = false
        staleDocumentID = nil
        cancelTimers()
        setCovered(false, reason: reason)
    }

    public func cancelTimers() {
        commitCapTask?.cancel()
        commitCapTask = nil
        absoluteCapTask?.cancel()
        absoluteCapTask = nil
        composerGraceTask?.cancel()
        composerGraceTask = nil
    }

    private func cancelComposerGrace() {
        composerGraceTask?.cancel()
        composerGraceTask = nil
    }

    private func setCovered(_ next: Bool, reason: String) {
        guard isContentCovered != next else { return }
        isContentCovered = next
        if !next {
            lastRevealReason = reason
        }
        onRevealChange?(next, reason)
    }

    private func scheduleCommitCap(for gen: UInt64) {
        commitCapTask?.cancel()
        guard capAfterCommit > 0 else { return }
        let ns = UInt64(capAfterCommit * 1_000_000_000)
        commitCapTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self, self.generation == gen else { return }
            self.revealImmediately(reason: "commitCap")
        }
    }

    private func scheduleAbsoluteCap(forLoad loadGen: UInt64) {
        absoluteCapTask?.cancel()
        guard absoluteCap > 0 else { return }
        let ns = UInt64(absoluteCap * 1_000_000_000)
        absoluteCapTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self, self.loadGeneration == loadGen else { return }
            self.revealImmediately(reason: "absoluteCap")
        }
    }

    private func scheduleComposerGraceIfNeeded(for gen: UInt64) {
        guard composerGraceTask == nil else { return }
        guard composerGrace > 0 else {
            revealImmediately(reason: "composerGrace")
            return
        }
        let ns = UInt64(composerGrace * 1_000_000_000)
        composerGraceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self, self.generation == gen else { return }
            self.revealImmediately(reason: "composerGrace")
        }
    }
}
