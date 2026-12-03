import Foundation
import Testing
@testable import MinimalXCore

@Suite("Share & Handoff Policy")
struct ShareAndHandoffPolicyTests {
    @Test("Context-menu share prefers a valid right-clicked post over the active page")
    func shareTargetPrefersContextPost() throws {
        let contextPost = try #require(URL(string: "https://x.com/alice/status/123456789"))
        let currentHome = try #require(URL(string: "https://x.com/home"))

        let target = XSharePolicy.shareTarget(contextPost: contextPost, currentPage: currentHome)
        #expect(target == XShareTarget(url: contextPost, isPost: true))
    }

    @Test("Context-menu share ignores invalid context URLs and falls back to the active page")
    func shareTargetIgnoresInvalidContextAndFallsBack() throws {
        let badContext = try #require(URL(string: "https://evil.example/alice/status/123456789"))
        let threadPage = try #require(URL(string: "https://x.com/jack/status/20"))
        let profilePage = try #require(URL(string: "https://x.com/jack"))
        let homePage = try #require(URL(string: "https://x.com/home"))

        #expect(
            XSharePolicy.shareTarget(contextPost: badContext, currentPage: threadPage)
                == XShareTarget(url: threadPage, isPost: true)
        )
        #expect(
            XSharePolicy.shareTarget(contextPost: nil, currentPage: profilePage)
                == XShareTarget(url: profilePage, isPost: false)
        )
        #expect(
            XSharePolicy.shareTarget(contextPost: nil, currentPage: homePage)
                == XShareTarget(url: homePage, isPost: false)
        )
    }

    @Test("Media overlay URLs normalize to their post URL for Share and Handoff")
    func mediaOverlaysNormalizeToPostURL() throws {
        let photoOverlay = try #require(URL(string: "https://x.com/alice/status/101/photo/2"))
        let videoOverlay = try #require(URL(string: "https://x.com/alice/status/101/video/1"))
        let expectedPost = try #require(URL(string: "https://x.com/alice/status/101"))

        #expect(XSharePolicy.shareablePage(for: photoOverlay) == XShareTarget(url: expectedPost, isPost: true))
        #expect(XSharePolicy.shareablePage(for: videoOverlay) == XShareTarget(url: expectedPost, isPost: true))
        #expect(XHandoffPolicy.handoffURL(for: photoOverlay) == expectedPost)
        #expect(XHandoffPolicy.handoffURL(for: videoOverlay) == expectedPost)
    }

    @Test("Share and Handoff exclude auth, challenge, settings, compose, root, external, and blocked pages")
    func shareAndHandoffExcludeSensitiveAndNonXPages() throws {
        let excluded = [
            "https://x.com/",
            "https://x.com/i/flow/login",
            "https://x.com/login",
            "https://x.com/account/access",
            "https://x.com/i/jf/onboarding/web",
            "https://x.com/settings/account",
            "https://x.com/compose/post",
            "https://accounts.google.com/o/oauth2/auth",
            "https://example.com/article",
            "mailto:someone@example.com",
            "javascript:alert(1)",
        ]

        for raw in excluded {
            let url = try #require(URL(string: raw))
            #expect(XSharePolicy.shareTarget(contextPost: nil, currentPage: url) == nil, "Expected nil share target for \(raw)")
            #expect(XHandoffPolicy.handoffURL(for: url) == nil, "Expected nil Handoff URL for \(raw)")
        }
        #expect(XHandoffPolicy.handoffURL(for: nil) == nil)
    }

    @Test("Handoff offers posts, profiles, home, notifications, and search pages")
    func handoffOffersSafeXPages() throws {
        let allowed = [
            "https://x.com/home",
            "https://x.com/notifications",
            "https://x.com/search?q=swift",
            "https://x.com/jack",
            "https://x.com/jack/status/20",
        ]

        for raw in allowed {
            let url = try #require(URL(string: raw))
            #expect(XHandoffPolicy.handoffURL(for: url) == url)
        }
    }
}
