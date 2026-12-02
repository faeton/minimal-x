import Foundation
import Testing
@testable import MinimalXCore

@Suite("XURLPolicy, UserAgentProvider, and ResourceLoader")
struct MinimalXCorePolicyTests {
    @Test("Accepts exact HTTPS X home routes and rejects non-HTTPS or deceptive hosts")
    func exactHomeOriginAndDeceptiveHosts() {
        #expect(XURLPolicy.classify(URL(string: "https://x.com/home")!) == .minimalHome)
        #expect(XURLPolicy.classify(URL(string: "https://x.com/home/")!) == .minimalHome)
        #expect(XURLPolicy.classify(URL(string: "https://x.com/home?ref=app")!) == .minimalHome)
        #expect(XURLPolicy.classify(URL(string: "https://twitter.com/home")!) == .minimalHome)
        #expect(XURLPolicy.classify(URL(string: "https://mobile.x.com/home")!) == .minimalHome)
        #expect(XURLPolicy.isMinimalModeEligible(url: URL(string: "https://x.com/home")))

        // Non-HTTPS must never qualify for minimal mode or in-app X origin.
        #expect(XURLPolicy.classify(URL(string: "http://x.com/home")!) == .external)
        #expect(!XURLPolicy.isMinimalModeEligible(url: URL(string: "http://x.com/home")))

        // Deceptive lookalike hosts and embedded userinfo must be rejected.
        let deceptive = [
            "https://x.com.evil.example/home",
            "https://notx.com/home",
            "https://evil-twitter.com/home",
            "https://x.com@evil.example/home",
        ]
        for raw in deceptive {
            let url = URL(string: raw)!
            #expect(!XURLPolicy.isXOrigin(url), "Deceptive URL must not match X origin: \(raw)")
            #expect(!XURLPolicy.isMinimalModeEligible(url: url))
        }
        #expect(XURLPolicy.classify(URL(string: "https://x.com@evil.example/home")!) == .blocked)
    }

    @Test("JavaScript dialogs are titled X only for X pages and name any other site")
    func dialogTitlePolicy() {
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "x.com") == "X")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "api.x.com") == "X")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "twitter.com") == "X")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "evilx.com") == "evilx.com says")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "x.com.evil.example") == "x.com.evil.example says")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "http", host: "x.com") == "x.com says")
        #expect(XURLPolicy.dialogTitle(forFrameOrigin: "https", host: "") == "This page says")
    }

    @Test("New Window duplicates the current X page and falls back to /home for auth, overlay, root, and external pages")
    func duplicableURLPolicy() throws {
        let thread = try #require(URL(string: "https://x.com/jack/status/20"))
        let profile = try #require(URL(string: "https://x.com/jack"))
        #expect(XURLPolicy.duplicableURL(thread) == thread)
        #expect(XURLPolicy.duplicableURL(profile) == profile)
        #expect(XURLPolicy.duplicableURL(XURLPolicy.notificationsURL) == XURLPolicy.notificationsURL)
        #expect(XURLPolicy.duplicableURL(nil) == XURLPolicy.homeURL)
        #expect(XURLPolicy.duplicableURL(URL(string: "https://x.com/i/flow/login")) == XURLPolicy.homeURL)
        #expect(XURLPolicy.duplicableURL(URL(string: "https://x.com/")) == XURLPolicy.homeURL)
        #expect(XURLPolicy.duplicableURL(URL(string: "https://x.com/jack/status/20/photo/1")) == XURLPolicy.homeURL)
        #expect(XURLPolicy.duplicableURL(URL(string: "https://example.com/")) == XURLPolicy.homeURL)
    }

    @Test("Window session round-trips open windows in order, restores safe URLs, caps count, and ignores corrupt data")
    func windowSessionSnapshots() throws {
        let windows = [
            MinimalXWindowSnapshot(url: "https://x.com/home", frame: "{{100, 200}, {500, 900}}"),
            MinimalXWindowSnapshot(url: "https://x.com/jack/status/20", frame: "{{128, 172}, {500, 900}}"),
            MinimalXWindowSnapshot(url: "https://x.com/i/flow/login", frame: "{{156, 144}, {500, 900}}"),
        ]
        let decoded = MinimalXWindowSession.decode(MinimalXWindowSession.encode(windows))
        #expect(decoded == windows)
        #expect(decoded.map(\.restorableURL.absoluteString) == [
            "https://x.com/home",
            "https://x.com/jack/status/20",
            "https://x.com/home",
        ])

        let many = (0..<40).map { MinimalXWindowSnapshot(url: "https://x.com/u\($0)", frame: "{{0, 0}, {500, 900}}") }
        #expect(MinimalXWindowSession.decode(MinimalXWindowSession.encode(many)).count == MinimalXWindowSession.maxWindows)
        #expect(MinimalXWindowSession.decode(nil).isEmpty)
        #expect(MinimalXWindowSession.decode(Data("not json".utf8)).isEmpty)
        #expect(MinimalXWindowSnapshot(url: "javascript:alert(1)", frame: "").restorableURL == XURLPolicy.homeURL)
    }

    @Test("Classifies auth, challenge, settings, thread, and root routes cleanly")
    func routeClassification() {
        let authURLs = [
            "https://x.com/login",
            "https://x.com/logout",
            "https://x.com/i/flow/login",
            "https://x.com/i/flow/consent_flow",
            "https://x.com/i/jf/onboarding/web",
            "https://x.com/account/access",
            "https://x.com/i/oauth2/authorize",
            "https://accounts.google.com/o/oauth2/v2/auth",
            "https://appleid.apple.com/auth/authorize",
            "https://client-api.arkoselabs.com/fc/gc/",
            "https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b",
        ]
        for raw in authURLs {
            let url = URL(string: raw)!
            #expect(XURLPolicy.classify(url) == .authOrChallenge, "Expected authOrChallenge for \(raw)")
            #expect(!XURLPolicy.isMinimalModeEligible(url: url))
        }

        let threadURLs = [
            "https://x.com/jack/status/20",
            "https://twitter.com/user_name_1/status/1234567890123456789",
        ]
        for raw in threadURLs {
            let url = URL(string: raw)!
            #expect(XURLPolicy.classify(url) == .minimalThread, "Expected minimalThread for \(raw)")
            #expect(XURLPolicy.isMinimalModeEligible(url: url))
            #expect(!XURLPolicy.isHomeFeed(url: url))
        }

        let overlayURLs = [
            "https://x.com/jack/status/20/photo/1",
            "https://x.com/jack/status/20/video/1",
            "https://x.com/compose/post",
            "https://x.com/i/display",
        ]
        for raw in overlayURLs {
            let url = URL(string: raw)!
            #expect(XURLPolicy.classify(url) == .overlayOnX, "Expected overlayOnX for \(raw)")
            #expect(!XURLPolicy.isMinimalModeEligible(url: url))
            #expect(!XURLPolicy.isPullToRefreshEligible(url: url))
        }

        let browseURLs = [
            "https://x.com/Samann_ai",
            "https://x.com/Samann_ai/with_replies",
            "https://x.com/home/lists",
            "https://x.com/explore",
            "https://x.com/notifications",
            "https://x.com/i/bookmarks",
        ]
        for raw in browseURLs {
            let url = URL(string: raw)!
            #expect(XURLPolicy.classify(url) == .minimalBrowse, "Expected minimalBrowse for \(raw)")
            #expect(XURLPolicy.isMinimalModeEligible(url: url))
            #expect(!XURLPolicy.isHomeFeed(url: url))
        }

        let standardXURLs = [
            "https://x.com/",
            "https://x.com/settings/account",
        ]
        for raw in standardXURLs {
            let url = URL(string: raw)!
            #expect(XURLPolicy.classify(url) == .standardX, "Expected standardX for \(raw)")
            #expect(!XURLPolicy.isMinimalModeEligible(url: url))
        }
    }

    @Test("Routes subframes in-app, outbound t.co externally, and blocks unsafe schemes")
    func navigationAndPopupDecisions() {
        let externalArticle = URL(string: "https://example.com/post")!
        let shortLink = URL(string: "https://t.co/abc123XYZ")!
        let fileURL = URL(string: "file:///etc/passwd")!
        let jsURL = URL(string: "javascript:alert(1)")!
        let aboutBlank = URL(string: "about:blank")!
        let appleAuth = URL(string: "https://appleid.apple.com/auth/authorize")!

        // Subframes are never blocked.
        #expect(XURLPolicy.decideNavigation(url: externalArticle, isMainFrame: false, isPopupWindow: false) == .allowInApp)

        // Main-frame external links and t.co open in default browser.
        #expect(XURLPolicy.decideNavigation(url: externalArticle, isMainFrame: true, isPopupWindow: false) == .openExternally(externalArticle))
        #expect(XURLPolicy.decideNavigation(url: shortLink, isMainFrame: true, isPopupWindow: false) == .openExternally(shortLink))

        // Main-frame auth and about:blank stay in-app.
        #expect(XURLPolicy.decideNavigation(url: appleAuth, isMainFrame: true, isPopupWindow: true) == .allowInApp)
        #expect(XURLPolicy.decideNavigation(url: aboutBlank, isMainFrame: true, isPopupWindow: true) == .allowInApp)

        // Unsafe schemes cancel.
        #expect(XURLPolicy.decideNavigation(url: fileURL, isMainFrame: true, isPopupWindow: false) == .cancel)
        #expect(XURLPolicy.decideNavigation(url: jsURL, isMainFrame: true, isPopupWindow: false) == .cancel)

        // Popup decisions preserve OAuth opener flow and open external target=_blank links outside.
        #expect(XURLPolicy.decidePopup(destinationURL: nil) == .createPopupWindow)
        #expect(XURLPolicy.decidePopup(destinationURL: aboutBlank) == .createPopupWindow)
        #expect(XURLPolicy.decidePopup(destinationURL: appleAuth) == .createPopupWindow)
        #expect(XURLPolicy.decidePopup(destinationURL: shortLink) == .openExternally(shortLink))
        #expect(XURLPolicy.decidePopup(destinationURL: externalArticle) == .openExternally(externalArticle))
        #expect(XURLPolicy.decidePopup(destinationURL: fileURL) == .cancel)
    }

    @Test("Parses Safari Info.plist version and falls back safely on malformed input")
    func userAgentFormatting() throws {
        let validPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleShortVersionString</key>
            <string>27.2.1</string>
        </dict>
        </plist>
        """.data(using: .utf8)!

        #expect(UserAgentProvider.parseSafariVersion(fromPlistData: validPlist) == "27.2.1")
        #expect(UserAgentProvider.formatApplicationName(safariVersion: "27.2.1") == "Version/27.2.1 Safari/605.1.15")

        let invalidPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>Chrome/120</string></dict></plist>
        """.data(using: .utf8)!

        #expect(UserAgentProvider.parseSafariVersion(fromPlistData: invalidPlist) == nil)
        #expect(UserAgentProvider.formatApplicationName(safariVersion: "bad version") == "Version/18.0 Safari/605.1.15")

        // Missing plist path uses deterministic fallback.
        let missingURL = URL(fileURLWithPath: "/nonexistent/Safari/Info.plist")
        #expect(UserAgentProvider.safariApplicationNameForUserAgent(safariPlistURL: missingURL) == "Version/18.0 Safari/605.1.15")
    }

    @Test("Loads valid bundled assets and fails loudly when strict app resource directory is missing files")
    func resourceLoaderAndRuleListSyntax() throws {
        let loader = MinimalXResourceLoader()
        let assets = try loader.loadAssets()

        #expect(assets.layoutCSS.contains("html[data-xmin=\"on\"]"))
        #expect(assets.bridgeScript.contains("__minimalXBridge"))

        // Validate minimal-rules.json structure and strict data-xmin scoping.
        let data = try #require(assets.ruleListJSON.data(using: .utf8))
        let parsed = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        let rules = try #require(parsed)
        #expect(rules.count >= 8)

        for rule in rules {
            let trigger = try #require(rule["trigger"] as? [String: Any])
            let domains = try #require(trigger["if-domain"] as? [String])
            #expect(domains.contains("*x.com"))
            #expect(domains.contains("*twitter.com"))

            let action = try #require(rule["action"] as? [String: Any])
            #expect(action["type"] as? String == "css-display-none")
            let selector = try #require(action["selector"] as? String)
            // Chrome rules are scoped to Minimal mode; the composer rule is scoped to Hide Composer only,
            // so the composer stays hidden in Full X (left panel open).
            let composerScoped = selector.hasPrefix("html[data-xmin-composer=\"hidden\"] [data-xmin-role=\"inline-composer\"]")
            #expect(selector.hasPrefix("html[data-xmin=\"on\"] ") || composerScoped)
            #expect(selector.contains(":not([data-xmin-has-dialog=\"true\"])"))
            #expect(!selector.contains("placementTracking"))
            #expect(!selector.contains("cellInnerDiv"))
            #expect(!selector.contains("[role=\"dialog\"]"))
        }

        // Strict app resource directory must fail loudly rather than reading from build output.
        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minimalx-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: emptyDir) }

        let strictLoader = MinimalXResourceLoader(strictResourceDirectory: emptyDir)
        #expect(throws: MinimalXResourceError.missingAppResource(
            name: "minimal-rules",
            extension: "json",
            directory: emptyDir.path
        )) {
            _ = try strictLoader.loadAssets()
        }
    }

    private static func findForbiddenCSSViolations(in css: String) -> [String] {
        // Strip CSS block comments before inspecting active declarations/selectors.
        let stripped = css.replacingOccurrences(
            of: #"/\*[\s\S]*?\*/"#,
            with: "",
            options: .regularExpression
        )

        let patterns: [(label: String, regex: String)] = [
            ("forbidden-property", #"(?i)(?:^|[;{\s])(overflow(?:-[xy])?|height|min-height|max-height|justify-content|position|top|transform|contain|content-visibility|will-change|display|scroll-behavior)\s*:"#),
            ("body-selector", #"(?i)(?:^|[}\s,>+~(])body(?:\s*[{,:.#\[>+~)]|\s+)"#),
        ]

        var hits: [String] = []
        let nsRange = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
        for item in patterns {
            if let regex = try? NSRegularExpression(pattern: item.regex),
               let match = regex.firstMatch(in: stripped, range: nsRange),
               let range = Range(match.range, in: stripped) {
                hits.append("\(item.label): \(stripped[range].trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
        return hits
    }

    @Test("Lints minimal-layout.css to forbid overflow, vertical-axis, and virtualizer-breaking properties")
    func layoutCSSForbidsVirtualizerHazards() throws {
        let assets = try MinimalXResourceLoader().loadAssets()
        let violations = Self.findForbiddenCSSViolations(in: assets.layoutCSS)
        #expect(violations.isEmpty, "Unexpected CSS violations: \(violations)")

        // Prove the linter rejects spaced property syntax and body overflow selectors.
        #expect(!Self.findForbiddenCSSViolations(in: "html[data-xmin=\"on\"] div { height : 1px; }").isEmpty)
        #expect(!Self.findForbiddenCSSViolations(in: "html[data-xmin=\"on\"] body { margin: 0; }").isEmpty)
        #expect(!Self.findForbiddenCSSViolations(in: "html>body { margin: 0; }").isEmpty)
        #expect(!Self.findForbiddenCSSViolations(in: "div { overflow-x : hidden; }").isEmpty)
    }
}
