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
///
/// The page is uncovered only when it is ready (or is a page Minimal does not apply to), never on a
/// timer: on a slow connection an early reveal would show the panels the user hid. When a covered page
/// is still not ready `stallAfterCommit` seconds after it committed, `onStall` lets the app decide
/// (reveal a page that already follows the user's settings, or offer Full X and Reload).
@MainActor
public final class RevealGate {
    public let stallAfterCommit: TimeInterval
    public let composerGrace: TimeInterval

    public private(set) var isContentCovered: Bool
    public private(set) var isArmedForNextCommit: Bool = false
    public private(set) var generation: UInt64 = 0
    public private(set) var staleDocumentID: String?
    public private(set) var staleDocumentIDs: Set<String> = []
    public private(set) var lastObservedDocumentID: String?
    public private(set) var lastRevealReason: String = ""

    /// Invoked whenever `isContentCovered` changes (`(covered, reason)`).
    public var onRevealChange: ((Bool, String) -> Void)?
    /// Invoked once per load when the page is still covered `stallAfterCommit` seconds after commit.
    public var onStall: (() -> Void)?

    private var seenDocumentIDs: Set<String> = []
    private var stallTask: Task<Void, Never>?
    private var composerGraceTask: Task<Void, Never>?

    public init(
        startCovered: Bool = true,
        stallAfterCommit: TimeInterval = 12.0,
        composerGrace: TimeInterval = 0.25
    ) {
        self.isContentCovered = startCovered
        self.stallAfterCommit = stallAfterCommit
        self.composerGrace = composerGrace
    }

    /// Covers for a cold load (already covered, or covering again for a new full load).
    public func startColdLoad() {
        generation &+= 1
        cancelTimers()
        setCovered(true, reason: "coldStart")
    }

    /// Arms a reload or navigation to cover at `didCommit`, keeping the old page visible
    /// while the network request is in flight.
    public func armForLoad() {
        isArmedForNextCommit = true
        generation &+= 1
        cancelTimers()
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
        setCovered(true, reason: "didCommit")
        scheduleStallCheck(for: gen)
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

    /// True when `state` comes from a document this gate already left behind.
    public func isStale(_ state: MinimalXPageState) -> Bool {
        !state.documentID.isEmpty && staleDocumentIDs.contains(state.documentID)
    }

    /// Reveals immediately (for errors, non-minimal switch, a slow page that is ready, or the user's choice).
    public func revealImmediately(reason: String) {
        isArmedForNextCommit = false
        staleDocumentID = nil
        cancelTimers()
        setCovered(false, reason: reason)
    }

    public func cancelTimers() {
        stallTask?.cancel()
        stallTask = nil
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

    private func scheduleStallCheck(for gen: UInt64) {
        stallTask?.cancel()
        guard stallAfterCommit > 0 else { return }
        let ns = UInt64(stallAfterCommit * 1_000_000_000)
        stallTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self, self.generation == gen, self.isContentCovered else { return }
            self.stallTask = nil
            self.onStall?()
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
