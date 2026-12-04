import Foundation
import Testing
@testable import MinimalXCore

@Suite("RevealGate and RevealReadiness")
struct RevealGateTests {
    private static func makeState(
        documentID: String = "doc-1",
        url: String = "https://x.com/home",
        pathname: String = "/home",
        minimalActive: Bool = true,
        reason: MinimalXGateReason = .active,
        authOrChallengeDetected: Bool = false,
        tweetCount: Int = 2,
        composerHidden: Bool = true
    ) -> MinimalXPageState {
        MinimalXPageState(
            documentID: documentID,
            trigger: "test",
            url: url,
            pathname: pathname,
            minimalRequested: true,
            minimalActive: minimalActive,
            reason: reason,
            hasPrimaryColumn: reason == .active,
            hasLoggedInMarker: reason == .active,
            authOrChallengeDetected: authOrChallengeDetected,
            hasOpenDialog: false,
            atTop: true,
            tweetCount: tweetCount,
            composerHidden: composerHidden,
            composerIncludesPostButton: composerHidden,
            composerStopReason: composerHidden ? "soleRoot" : "none",
            composerDepth: composerHidden ? 10 : 0,
            adoptedStyleSheetApplied: minimalActive,
            primaryX: 0,
            primaryWidth: 500,
            viewportWidth: 500
        )
    }

    @Test("RevealReadiness decision table covers modes, routes, reasons, and composer grace")
    func decisionTable() {
        let homeURL = URL(string: "https://x.com/home")!
        let profileURL = URL(string: "https://x.com/Samann_ai")!
        let threadURL = URL(string: "https://x.com/jack/status/20")!
        let loginURL = URL(string: "https://x.com/i/flow/login")!
        let settingsURL = URL(string: "https://x.com/settings/account")!
        let rootURL = URL(string: "https://x.com/")!

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(reason: .pending, tweetCount: 0, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: false,
                hideComposer: true
            ) == .revealNow(reason: "minimalDisabled")
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: false, reason: .active, authOrChallengeDetected: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .revealNow(reason: "authOrChallenge")
        )

        for nonMinimal in [loginURL, settingsURL, rootURL] {
            #expect(
                RevealReadiness.decide(
                    state: Self.makeState(url: nonMinimal.absoluteString, pathname: nonMinimal.path, reason: .pending, tweetCount: 0, composerHidden: false),
                    currentURL: nonMinimal,
                    minimalModeEnabled: true,
                    hideComposer: true
                ) == .revealNow(reason: "nonMinimalRoute")
            )
        }

        let definiteReasons: [MinimalXGateReason] = [
            .userDisabled,
            .disallowedRoute,
            .authOrChallengeDetected,
            .notLoggedIn,
            .missingPrimaryColumn,
            .unknown,
        ]
        for reason in definiteReasons {
            #expect(
                RevealReadiness.decide(
                    state: Self.makeState(minimalActive: false, reason: reason, tweetCount: 0, composerHidden: false),
                    currentURL: homeURL,
                    minimalModeEnabled: true,
                    hideComposer: true
                ) == .revealNow(reason: "definite-\(reason.rawValue)")
            )
        }

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .pending, tweetCount: 0, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .keepCovered
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .active, tweetCount: 0, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .keepCovered
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .active, tweetCount: 0, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .revealNow(reason: "homeReady")
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .active, tweetCount: 2, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .revealNow(reason: "homeReady")
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .active, tweetCount: 0, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: false
            ) == .revealNow(reason: "homeReady")
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(minimalActive: true, reason: .active, tweetCount: 2, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .waitWithComposerGrace
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(url: profileURL.absoluteString, pathname: "/samann_ai", reason: .active, tweetCount: 0, composerHidden: false),
                currentURL: profileURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .revealNow(reason: "browseReady")
        )

        #expect(
            RevealReadiness.decide(
                state: Self.makeState(url: threadURL.absoluteString, pathname: "/jack/status/20", reason: .active, tweetCount: 0, composerHidden: false),
                currentURL: threadURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == .revealNow(reason: "browseReady")
        )
    }

    @Test("Reload arms until didCommit, ignores stale documentID, and reveals on new document ready")
    @MainActor
    func reloadAndStaleDocumentFiltering() {
        let gate = RevealGate(startCovered: true, stallAfterCommit: 5.0, composerGrace: 0.25)
        defer { gate.cancelTimers() }

        var events: [(Bool, String)] = []
        gate.onRevealChange = { covered, reason in
            events.append((covered, reason))
        }

        let homeURL = URL(string: "https://x.com/home")!

        // Initial cold load reveals once doc-1 reports active home with tweets and hidden composer.
        gate.startColdLoad()
        gate.handleDidCommit()
        #expect(gate.isContentCovered == true)

        let revealedInitial = gate.handlePageState(
            Self.makeState(documentID: "doc-1", reason: .active, tweetCount: 3, composerHidden: true),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(revealedInitial == true)
        #expect(gate.isContentCovered == false)
        #expect(gate.lastRevealReason == "homeReady")

        // Arm reload -> stays uncovered while network request is in flight.
        gate.armForLoad()
        #expect(gate.isContentCovered == false)
        #expect(gate.isArmedForNextCommit == true)

        // Commit -> covers immediately and remembers doc-1 as stale.
        gate.handleDidCommit()
        #expect(gate.isContentCovered == true)
        #expect(gate.isArmedForNextCommit == false)
        #expect(gate.staleDocumentID == "doc-1")

        // Late message from doc-1 must be ignored.
        let ignoredStale = gate.handlePageState(
            Self.makeState(documentID: "doc-1", reason: .active, tweetCount: 5, composerHidden: true),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(ignoredStale == false)
        #expect(gate.isContentCovered == true)

        // Pending message from doc-2 keeps covered.
        let pendingDoc2 = gate.handlePageState(
            Self.makeState(documentID: "doc-2", reason: .pending, tweetCount: 0, composerHidden: false),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(pendingDoc2 == false)
        #expect(gate.isContentCovered == true)

        // Ready message from doc-2 reveals cleanly.
        let revealedDoc2 = gate.handlePageState(
            Self.makeState(documentID: "doc-2", reason: .active, tweetCount: 2, composerHidden: true),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(revealedDoc2 == true)
        #expect(gate.isContentCovered == false)
        #expect(events.map(\.1) == ["homeReady", "didCommit", "homeReady"])
    }

    @Test("Overlapping reloads reject late active messages from every superseded document")
    @MainActor
    func overlappingReloadsIgnoreAllStaleDocumentIDs() {
        let gate = RevealGate(startCovered: true, stallAfterCommit: 5.0, composerGrace: 0.25)
        defer { gate.cancelTimers() }

        let homeURL = URL(string: "https://x.com/home")!

        // Document A is active and revealed.
        gate.startColdLoad()
        gate.handleDidCommit()
        #expect(
            gate.handlePageState(
                Self.makeState(documentID: "doc-A", reason: .active, tweetCount: 2, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == true
        )
        #expect(gate.isContentCovered == false)

        // Reload B commits and posts a pending state.
        gate.armForLoad()
        gate.handleDidCommit()
        #expect(gate.isContentCovered == true)
        #expect(
            gate.handlePageState(
                Self.makeState(documentID: "doc-B", reason: .pending, tweetCount: 0, composerHidden: false),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == false
        )

        // Late message from superseded doc-A arrives while B is loading; must not erase B from seen docs.
        #expect(
            gate.handlePageState(
                Self.makeState(documentID: "doc-A", reason: .active, tweetCount: 2, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == false
        )

        // Reload C commits before B finishes. Both A and B must now be stale.
        gate.armForLoad()
        gate.handleDidCommit()
        #expect(gate.isContentCovered == true)
        #expect(gate.staleDocumentIDs.contains("doc-A"))
        #expect(gate.staleDocumentIDs.contains("doc-B"))

        // Late active message from doc-B must NOT reveal doc-C.
        #expect(
            gate.handlePageState(
                Self.makeState(documentID: "doc-B", reason: .active, tweetCount: 4, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == false
        )
        #expect(gate.isContentCovered == true)

        // Fresh active message from doc-C reveals cleanly.
        #expect(
            gate.handlePageState(
                Self.makeState(documentID: "doc-C", reason: .active, tweetCount: 2, composerHidden: true),
                currentURL: homeURL,
                minimalModeEnabled: true,
                hideComposer: true
            ) == true
        )
        #expect(gate.isContentCovered == false)
    }

    @MainActor
    private static func waitUntil(
        timeoutSeconds: TimeInterval = 2.0,
        condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if condition() {
                return
            }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
    }

    @Test("Composer grace reveals after delay if no composer mounts, or earlier if composer hides")
    @MainActor
    func composerGraceBehavior() async {
        let homeURL = URL(string: "https://x.com/home")!

        // Case 1: Tweets arrive without composer -> reveals after grace timer.
        let gate1 = RevealGate(startCovered: true, stallAfterCommit: 5.0, composerGrace: 0.08)
        defer { gate1.cancelTimers() }
        gate1.startColdLoad()
        gate1.handleDidCommit()

        let immediate = gate1.handlePageState(
            Self.makeState(documentID: "doc-grace", reason: .active, tweetCount: 2, composerHidden: false),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(immediate == false)
        #expect(gate1.isContentCovered == true)

        await Self.waitUntil { !gate1.isContentCovered }
        #expect(gate1.isContentCovered == false)
        #expect(gate1.lastRevealReason == "composerGrace")

        // Case 2: Composer hides before grace expires -> reveals immediately as homeReady.
        let gate2 = RevealGate(startCovered: true, stallAfterCommit: 5.0, composerGrace: 0.4)
        defer { gate2.cancelTimers() }
        gate2.startColdLoad()
        gate2.handleDidCommit()

        _ = gate2.handlePageState(
            Self.makeState(documentID: "doc-early", reason: .active, tweetCount: 2, composerHidden: false),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(gate2.isContentCovered == true)

        let revealed = gate2.handlePageState(
            Self.makeState(documentID: "doc-early", reason: .active, tweetCount: 2, composerHidden: true),
            currentURL: homeURL,
            minimalModeEnabled: true,
            hideComposer: true
        )
        #expect(revealed == true)
        #expect(gate2.isContentCovered == false)
        #expect(gate2.lastRevealReason == "homeReady")
    }

    @Test("A slow page is never revealed on a timer: the stall check fires once per load and a newer commit restarts it")
    @MainActor
    func stallCheckNeverRevealsOnItsOwn() async {
        // 1. After commit with no ready state, the gate stays covered and asks the app once.
        let gate = RevealGate(startCovered: true, stallAfterCommit: 0.08, composerGrace: 0.25)
        defer { gate.cancelTimers() }
        var stallCount = 0
        gate.onStall = { stallCount += 1 }
        gate.startColdLoad()
        gate.handleDidCommit()
        await Self.waitUntil { stallCount == 1 }
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(stallCount == 1)
        #expect(gate.isContentCovered == true)

        // 2. A load that never commits is not given up on by a timer either.
        let uncommitted = RevealGate(startCovered: true, stallAfterCommit: 0.08, composerGrace: 0.25)
        defer { uncommitted.cancelTimers() }
        var uncommittedStalls = 0
        uncommitted.onStall = { uncommittedStalls += 1 }
        uncommitted.startColdLoad()
        try? await Task.sleep(nanoseconds: 250_000_000)
        #expect(uncommitted.isContentCovered == true)
        #expect(uncommittedStalls == 0)

        // 3. A newer commit restarts the clock, and a reveal cancels the pending check.
        let genGate = RevealGate(startCovered: true, stallAfterCommit: 0.18, composerGrace: 0.25)
        defer { genGate.cancelTimers() }
        var genStalls = 0
        genGate.onStall = { genStalls += 1 }
        genGate.startColdLoad()
        genGate.handleDidCommit()
        try? await Task.sleep(nanoseconds: 80_000_000)
        genGate.handleDidCommit()
        try? await Task.sleep(nanoseconds: 120_000_000)
        #expect(genStalls == 0)
        await Self.waitUntil { genStalls == 1 }
        #expect(genGate.isContentCovered == true)

        let revealed = RevealGate(startCovered: true, stallAfterCommit: 0.08, composerGrace: 0.25)
        defer { revealed.cancelTimers() }
        var revealedStalls = 0
        revealed.onStall = { revealedStalls += 1 }
        revealed.startColdLoad()
        revealed.handleDidCommit()
        revealed.revealImmediately(reason: "homeReady")
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(revealedStalls == 0)
    }
}
