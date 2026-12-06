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

    @Test("Window snapshots keep every column in order, and 1.3.0 sessions without columns still restore")
    func windowSessionColumns() throws {
        let columns = [
            URL(string: "https://x.com/home")!,
            URL(string: "https://x.com/jack/status/20")!,
            URL(string: "https://x.com/i/flow/login")!,
        ]
        let snapshot = MinimalXWindowSnapshot(columnURLs: columns, frame: "{{100, 200}, {1500, 900}}")
        #expect(snapshot.url == "https://x.com/home")
        let decoded = try #require(MinimalXWindowSession.decode(MinimalXWindowSession.encode([snapshot])).first)
        #expect(decoded == snapshot)
        #expect(decoded.restorableColumnURLs.map(\.absoluteString) == [
            "https://x.com/home",
            "https://x.com/jack/status/20",
            "https://x.com/home",
        ])

        // Session JSON written by 1.3.0: no "columns" key.
        let legacy = Data(#"[{"url":"https://x.com/notifications","frame":"{{10, 20}, {500, 900}}"}]"#.utf8)
        let legacyDecoded = try #require(MinimalXWindowSession.decode(legacy).first)
        #expect(legacyDecoded.columns == nil)
        #expect(legacyDecoded.restorableColumnURLs.map(\.absoluteString) == ["https://x.com/notifications"])

        let many = (0..<40).map { URL(string: "https://x.com/u\($0)")! }
        #expect(MinimalXWindowSnapshot(columnURLs: many, frame: "").restorableColumnURLs.count == MinimalXWindowSession.maxColumns)
        #expect(MinimalXWindowSnapshot(columnURLs: [], frame: "").restorableColumnURLs == [XURLPolicy.homeURL])
        #expect(MinimalXWindowSnapshot(url: "https://x.com/a", frame: "", columns: []).restorableColumnURLs.map(\.absoluteString) == ["https://x.com/a"])
    }

    @Test("Tabs: pages open in their own tab, posts and profiles in Home, and unusable pages reload the tab root")
    func columnTabRouting() {
        #expect(XPageSection.home.rootURL == XURLPolicy.homeURL)
        #expect(XPageSection.notifications.rootURL == XURLPolicy.notificationsURL)
        #expect(XPageSection.search.rootURL == XURLPolicy.searchURL)
        #expect(XPageSection.grok.rootURL.absoluteString == "https://x.com/i/grok")
        #expect(XPageSection.allCases == [.home, .grok, .notifications, .search])
        #expect(XPageSection.tab(for: URL(string: "https://x.com/notifications/mentions")) == .notifications)
        #expect(XPageSection.tab(for: URL(string: "https://x.com/search?q=swift")) == .search)
        #expect(XPageSection.tab(for: URL(string: "https://x.com/jack/status/20")) == .home)
        #expect(XPageSection.tab(for: URL(string: "https://x.com/jack")) == .home)
        #expect(XPageSection.tab(for: URL(string: "https://x.com/i/bookmarks")) == .home)
        #expect(XPageSection.tab(for: nil) == .home)

        #expect(XPageSection.needsRootReload(nil))
        #expect(XPageSection.needsRootReload(URL(string: "https://x.com/")))
        #expect(XPageSection.needsRootReload(URL(string: "https://x.com/i/flow/login")))
        #expect(XPageSection.needsRootReload(URL(string: "https://example.com/notifications")))
        #expect(!XPageSection.needsRootReload(URL(string: "https://x.com/notifications")))
        #expect(!XPageSection.needsRootReload(URL(string: "https://x.com/jack/status/20")))

        // Copies (new column, New Window) never take the shared Notifications or Search page.
        #expect(XPageSection.pageForCopy(of: URL(string: "https://x.com/notifications")) == XURLPolicy.homeURL)
        #expect(XPageSection.pageForCopy(of: URL(string: "https://x.com/explore")) == XURLPolicy.homeURL)
        #expect(XPageSection.pageForCopy(of: URL(string: "https://x.com/i/grok?conversation=123")) == XURLPolicy.homeURL)
        #expect(XPageSection.pageForCopy(of: URL(string: "https://x.com/jack/status/20")).absoluteString == "https://x.com/jack/status/20")
        #expect(XPageSection.pageForCopy(of: URL(string: "https://x.com/i/flow/login")) == XURLPolicy.homeURL)
    }

    @Test("Column tabs save each opened tab's page, restore safe pages, and older sessions open each page in its tab")
    func columnTabsSnapshots() throws {
        let tabs = MinimalXColumnTabs(active: .notifications, pages: [
            .home: URL(string: "https://x.com/jack/status/20")!,
            .notifications: URL(string: "https://x.com/notifications/mentions")!,
            .search: URL(string: "https://x.com/i/flow/login")!,
        ])
        #expect(tabs.activeTab == .notifications)
        let restored = tabs.restorablePages
        #expect(restored[.home]?.absoluteString == "https://x.com/jack/status/20")
        #expect(restored[.notifications]?.absoluteString == "https://x.com/notifications/mentions")
        // A sign-in page saved in Search reopens at Search, not at Home.
        #expect(restored[.search] == XURLPolicy.searchURL)

        // The active tab always has a page, and an unknown tab name falls back to Home.
        #expect(MinimalXColumnTabs(active: .search, pages: [:]).restorablePages == [.search: XURLPolicy.searchURL])
        // A Grok conversation reopens where it was; sessions saved before Grok existed are unchanged.
        let grokChat = URL(string: "https://x.com/i/grok?conversation=123")!
        #expect(MinimalXColumnTabs(page: grokChat).activeTab == .grok)
        #expect(MinimalXColumnTabs(page: grokChat).restorablePages == [.grok: grokChat])
        let older = MinimalXColumnTabs(active: .notifications, pages: [.home: XURLPolicy.homeURL, .notifications: XURLPolicy.notificationsURL])
        #expect(older.restorablePages[.grok] == nil)
        var odd = MinimalXColumnTabs(page: XURLPolicy.homeURL)
        odd.active = "lists"
        #expect(odd.activeTab == .home)

        #expect(MinimalXColumnTabs(page: URL(string: "https://x.com/explore")!).activeTab == .search)

        // Round trip; older versions still read each column's showing page.
        let second = MinimalXColumnTabs(page: URL(string: "https://x.com/home")!)
        let snapshot = MinimalXWindowSnapshot(columnTabs: [tabs, second], frame: "{{0, 0}, {1000, 900}}")
        #expect(snapshot.columns == ["https://x.com/notifications/mentions", "https://x.com/home"])
        #expect(snapshot.url == "https://x.com/notifications/mentions")
        let decoded = MinimalXWindowSession.decode(MinimalXWindowSession.encode([snapshot]))
        #expect(decoded == [snapshot])
        #expect(decoded[0].restorableColumnTabs == [tabs, second])

        // A session saved before tabs: each column's page opens in the tab it belongs to.
        let legacyJSON = #"[{"url":"https://x.com/notifications","frame":"","columns":["https://x.com/notifications","https://x.com/jack"]}]"#
        let legacy = MinimalXWindowSession.decode(Data(legacyJSON.utf8))
        #expect(legacy.count == 1)
        #expect(legacy[0].tabs == nil)
        #expect(legacy[0].restorableColumnTabs.map(\.activeTab) == [.notifications, .home])

        #expect(MinimalXWindowSnapshot(columnTabs: [], frame: "").restorableColumnTabs.map(\.activeTab) == [.home])
        let many = Array(repeating: second, count: 40)
        #expect(MinimalXWindowSnapshot(columnTabs: many, frame: "").restorableColumnTabs.count == MinimalXWindowSession.maxColumns)
    }

    @Test("Notifications reloads in the background every five minutes only while hidden on its list and idle")
    func notificationsRefreshPolicy() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let list = URL(string: "https://x.com/notifications")
        let post = URL(string: "https://x.com/jack/status/20")
        let stale = start.addingTimeInterval(NotificationsRefreshPolicy.interval)
        let fresh = start.addingTimeInterval(NotificationsRefreshPolicy.interval - 1)

        #expect(NotificationsRefreshPolicy.shouldRefreshInBackground(lastLoadedAt: start, now: stale, isVisible: false, url: list, isLoading: false))
        #expect(!NotificationsRefreshPolicy.shouldRefreshInBackground(lastLoadedAt: start, now: fresh, isVisible: false, url: list, isLoading: false))
        #expect(!NotificationsRefreshPolicy.shouldRefreshInBackground(lastLoadedAt: start, now: stale, isVisible: true, url: list, isLoading: false))
        #expect(!NotificationsRefreshPolicy.shouldRefreshInBackground(lastLoadedAt: start, now: stale, isVisible: false, url: post, isLoading: false))
        #expect(!NotificationsRefreshPolicy.shouldRefreshInBackground(lastLoadedAt: start, now: stale, isVisible: false, url: list, isLoading: true))

        #expect(NotificationsRefreshPolicy.shouldRefreshOnShow(lastLoadedAt: start, now: stale, url: list))
        #expect(!NotificationsRefreshPolicy.shouldRefreshOnShow(lastLoadedAt: start, now: fresh, url: list))
        // Left on a post: showing the tab keeps you there however old it is.
        #expect(!NotificationsRefreshPolicy.shouldRefreshOnShow(lastLoadedAt: start, now: stale, url: post))
        #expect(NotificationsRefreshPolicy.shouldRefreshOnShow(lastLoadedAt: start, now: fresh, url: URL(string: "https://x.com/i/flow/login")))
        #expect(NotificationsRefreshPolicy.shouldRefreshOnShow(lastLoadedAt: start, now: fresh, url: nil))
    }

    @Test("Toolbar switcher marks Home, Grok, Notifications, and Search pages and nothing else")
    func pageSectionForURL() {
        func section(_ string: String) -> XPageSection? { XPageSection.of(URL(string: string)) }
        #expect(section("https://x.com/home") == .home)
        #expect(section("https://x.com/home/") == .home)
        #expect(section("https://twitter.com/home") == .home)
        #expect(section("https://x.com/notifications") == .notifications)
        #expect(section("https://x.com/notifications/mentions") == .notifications)
        #expect(section("https://x.com/explore") == .search)
        #expect(section("https://x.com/explore/tabs/for-you") == .search)
        #expect(section("https://x.com/search?q=swift&src=typed_query") == .search)
        #expect(section("https://x.com/i/grok") == .grok)
        #expect(section("https://x.com/i/grok?conversation=123") == .grok)

        // Other X pages, look-alike paths, other hosts, and non-HTTPS pages mark no segment.
        #expect(section("https://x.com/jack/status/20") == nil)
        #expect(section("https://x.com/jack") == nil)
        #expect(section("https://x.com/") == nil)
        #expect(section("https://x.com/homes") == nil)
        #expect(section("https://x.com/notificationsx") == nil)
        #expect(section("https://x.com/search-advanced") == nil)
        #expect(section("https://x.com/i/flow/login") == nil)
        // Forwards to another site; not the Grok page.
        #expect(section("https://x.com/i/grok-redirect?url=x") == nil)
        #expect(section("https://x.com/i/grokker") == nil)
        #expect(section("https://evil.example/home") == nil)
        #expect(section("http://x.com/home") == nil)
        #expect(XPageSection.of(nil) == nil)
    }

    @Test("Unread badge reads X's title count, caps at 99+, and ignores titles without a count")
    func unreadBadgeFromTitle() {
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(3) Home / X") == "3")
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(20+) Home / X") == "20+")
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(120) Home / X") == "99+")
        #expect(XPageTitle.unreadBadgeText(fromTitle: "Home / X") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(0) Home / X") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(beta) launch notes / X") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(3 Home / X") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: "() Home") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: "(٣) Home") == nil)
        #expect(XPageTitle.unreadBadgeText(fromTitle: nil) == nil)
    }

    @Test("Column layout: copies land beside their source, the window grows and shrinks by one column and stays on screen")
    func columnLayoutMath() {
        let w = MinimalXColumnLayout.columnWidth
        #expect(w == 500)
        #expect(MinimalXColumnLayout.maxColumnsPerWindow == 5)
        #expect(MinimalXColumnLayout.columnsFitting(visibleWidth: 1512) == 3)
        #expect(MinimalXColumnLayout.columnsFitting(visibleWidth: 1920) == 3)
        #expect(MinimalXColumnLayout.columnsFitting(visibleWidth: 2560) == 5)
        #expect(MinimalXColumnLayout.columnsFitting(visibleWidth: 400) == 1)
        #expect(MinimalXColumnLayout.visibleColumns(count: 2, fitting: 3) == 2)
        #expect(MinimalXColumnLayout.visibleColumns(count: 5, fitting: 3) == 3)

        // Five columns on a screen that fits three: offsets snap to column edges within 0...1000.
        #expect(MinimalXColumnLayout.snappedOffset(260, count: 5, visible: 3) == 500)
        #expect(MinimalXColumnLayout.snappedOffset(240, count: 5, visible: 3) == 0)
        #expect(MinimalXColumnLayout.snappedOffset(1800, count: 5, visible: 3) == 1000)
        #expect(MinimalXColumnLayout.snappedOffset(-90, count: 5, visible: 3) == 0)
        #expect(MinimalXColumnLayout.snappedOffset(700, count: 2, visible: 2) == 0)
        // Revealing a column scrolls the least needed to show it whole.
        #expect(MinimalXColumnLayout.revealOffset(index: 4, currentOffset: 0, count: 5, visible: 3) == 1000)
        #expect(MinimalXColumnLayout.revealOffset(index: 3, currentOffset: 0, count: 5, visible: 3) == 500)
        #expect(MinimalXColumnLayout.revealOffset(index: 0, currentOffset: 1000, count: 5, visible: 3) == 0)
        #expect(MinimalXColumnLayout.revealOffset(index: 2, currentOffset: 500, count: 5, visible: 3) == 500)
        // The traffic lights sit over the column at the window's left edge.
        #expect(MinimalXColumnLayout.leadingColumnIndex(offset: 0, count: 5) == 0)
        #expect(MinimalXColumnLayout.leadingColumnIndex(offset: 1000, count: 5) == 2)
        #expect(MinimalXColumnLayout.leadingColumnIndex(offset: 740, count: 5) == 1)
        #expect(MinimalXColumnLayout.windowWidth(columns: 3) == 1500)
        #expect(MinimalXColumnLayout.insertionIndex(copying: 1, left: false) == 2)
        #expect(MinimalXColumnLayout.insertionIndex(copying: 1, left: true) == 1)

        let visible = CGRect(x: 0, y: 0, width: 1512, height: 900)
        let one = CGRect(x: 300, y: 50, width: 500, height: 800)
        // Right: grows to the right in place.
        #expect(MinimalXColumnLayout.frameAfterInsert(one, left: false, visible: visible) == CGRect(x: 300, y: 50, width: 1000, height: 800))
        // Left: grows to the left so the existing column stays put.
        let middle = CGRect(x: 600, y: 50, width: 500, height: 800)
        #expect(MinimalXColumnLayout.frameAfterInsert(middle, left: true, visible: visible) == CGRect(x: 100, y: 50, width: 1000, height: 800))
        // Near the right screen edge: slides left to stay on screen.
        let nearRight = CGRect(x: 900, y: 50, width: 500, height: 800)
        #expect(MinimalXColumnLayout.frameAfterInsert(nearRight, left: false, visible: visible) == CGRect(x: 512, y: 50, width: 1000, height: 800))
        // Near the left screen edge, adding on the left: slides right to stay on screen.
        let nearLeft = CGRect(x: 100, y: 50, width: 500, height: 800)
        #expect(MinimalXColumnLayout.frameAfterInsert(nearLeft, left: true, visible: visible) == CGRect(x: 0, y: 50, width: 1000, height: 800))

        let three = CGRect(x: 0, y: 50, width: 1500, height: 800)
        #expect(MinimalXColumnLayout.frameAfterRemoving(three, index: 1, count: 3) == CGRect(x: 0, y: 50, width: 1000, height: 800))
        #expect(MinimalXColumnLayout.frameAfterRemoving(three, index: 0, count: 3) == CGRect(x: 500, y: 50, width: 1000, height: 800))
        #expect(MinimalXColumnLayout.frameAfterRemoving(one, index: 0, count: 1) == one)

        #expect(MinimalXColumnLayout.focusAfterClosing(0, remaining: 2) == 0)
        #expect(MinimalXColumnLayout.focusAfterClosing(2, remaining: 2) == 1)
        #expect(MinimalXColumnLayout.focusAfterClosing(1, remaining: 2) == 0)
        #expect(MinimalXColumnLayout.columnIndex(atX: 0, count: 3) == 0)
        #expect(MinimalXColumnLayout.columnIndex(atX: 499, count: 3) == 0)
        #expect(MinimalXColumnLayout.columnIndex(atX: 500, count: 3) == 1)
        #expect(MinimalXColumnLayout.columnIndex(atX: 1700, count: 3) == 2)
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
        let xThread = URL(string: "https://x.com/jack/status/20")!
        let xProfile = URL(string: "https://twitter.com/jack")!
        let xLogin = URL(string: "https://x.com/i/flow/login")!
        #expect(XURLPolicy.decidePopup(destinationURL: xThread) == .openInNewColumn(xThread))
        #expect(XURLPolicy.decidePopup(destinationURL: xProfile) == .openInNewColumn(xProfile))
        #expect(XURLPolicy.decidePopup(destinationURL: xLogin) == .createPopupWindow)
        #expect(XURLPolicy.decidePopup(destinationURL: shortLink) == .openExternally(shortLink))
        #expect(XURLPolicy.decidePopup(destinationURL: externalArticle) == .openExternally(externalArticle))
        #expect(XURLPolicy.decidePopup(destinationURL: fileURL) == .cancel)
    }

    @Test("Links to other sites always open in the browser; only X pages stay in the app")
    func otherSitesOpenInBrowser() throws {
        let article = try #require(URL(string: "https://example.com/story"))
        let shortLink = try #require(URL(string: "https://t.co/abc123"))
        let post = try #require(URL(string: "https://x.com/jack/status/20"))
        #expect(XURLPolicy.decideNavigation(url: article, isMainFrame: true, isPopupWindow: false) == .openExternally(article))
        #expect(XURLPolicy.decideNavigation(url: shortLink, isMainFrame: true, isPopupWindow: false) == .openExternally(shortLink))
        #expect(XURLPolicy.decideNavigation(url: post, isMainFrame: true, isPopupWindow: false) == .allowInApp)
        #expect(XURLPolicy.decidePopup(destinationURL: article) == .openExternally(article))
        #expect(XURLPolicy.decidePopup(destinationURL: shortLink) == .openExternally(shortLink))
        #expect(XURLPolicy.decidePopup(destinationURL: post) == .openInNewColumn(post))
    }

    @Test("Grok's Edit image link opens in the browser once, never as a column")
    func grokHandOffOpensInBrowser() throws {
        let edit = try #require(URL(string: "https://x.com/i/grok-redirect?redirect_after_login=%2Fimagine%3Fparent_x_post_id%3D20%26action%3Dimg_edit"))
        #expect(XURLPolicy.classify(edit) == .external)
        #expect(XURLPolicy.decidePopup(destinationURL: edit) == .openExternally(edit))
        #expect(XURLPolicy.decideNavigation(url: edit, isMainFrame: true, isPopupWindow: false) == .openExternally(edit))
        #expect(XURLPolicy.pastedLink(in: edit.absoluteString) == nil)
        // Grok's own X page is still an X page.
        let grok = try #require(URL(string: "https://x.com/i/grok"))
        #expect(XURLPolicy.decidePopup(destinationURL: grok) == .openInNewColumn(grok))
    }

    @Test("Paste Link finds the first X link in pasted text and nothing else")
    func pastedLinks() throws {
        func page(_ string: String) throws -> XPastedLink { .page(try #require(URL(string: string))) }
        #expect(XURLPolicy.pastedLink(in: "https://x.com/jack/status/20") == (try page("https://x.com/jack/status/20")))
        #expect(XURLPolicy.pastedLink(in: "  https://x.com/jack/status/20?s=46\n") == (try page("https://x.com/jack/status/20?s=46")))
        #expect(XURLPolicy.pastedLink(in: "http://twitter.com/jack") == (try page("https://twitter.com/jack")))
        #expect(XURLPolicy.pastedLink(in: "https://mobile.twitter.com/jack/status/20") == (try page("https://mobile.twitter.com/jack/status/20")))
        #expect(XURLPolicy.pastedLink(in: "x.com/jack/status/20") == (try page("https://x.com/jack/status/20")))
        // A message with a link in it: other sites are skipped, the X link wins.
        #expect(XURLPolicy.pastedLink(in: "see https://example.com/a and https://x.com/jack/status/20 lol") == (try page("https://x.com/jack/status/20")))
        // Preview mirrors go back to x.com.
        #expect(XURLPolicy.pastedLink(in: "https://fxtwitter.com/jack/status/20") == (try page("https://x.com/jack/status/20")))
        #expect(XURLPolicy.pastedLink(in: "https://d.fixupx.com/jack/status/20?lang=en") == (try page("https://x.com/jack/status/20")))
        #expect(XURLPolicy.pastedLink(in: "https://vxtwitter.com/jack/status/20") == (try page("https://x.com/jack/status/20")))
        // t.co is looked up before anything opens.
        #expect(XURLPolicy.pastedLink(in: "https://t.co/abc123") == .shortLink(try #require(URL(string: "https://t.co/abc123"))))
        #expect(XURLPolicy.pastedLink(in: "http://t.co/abc123") == .shortLink(try #require(URL(string: "https://t.co/abc123"))))
        // Nothing else opens.
        #expect(XURLPolicy.pastedLink(in: "https://example.com/story") == nil)
        #expect(XURLPolicy.pastedLink(in: "https://notx.com/jack") == nil)
        #expect(XURLPolicy.pastedLink(in: "https://x.com.evil.example/jack") == nil)
        #expect(XURLPolicy.pastedLink(in: "https://x.com@evil.example/") == nil)
        #expect(XURLPolicy.pastedLink(in: "javascript:alert(1)") == nil)
        #expect(XURLPolicy.pastedLink(in: "just some words") == nil)
        #expect(XURLPolicy.pastedLink(in: "") == nil)
        // A t.co destination counts only when it is an X page.
        #expect(XURLPolicy.xPage(for: try #require(URL(string: "https://x.com/jack/status/20"))) != nil)
        #expect(XURLPolicy.xPage(for: try #require(URL(string: "https://blog.example.com/post"))) == nil)
    }

    @Test("t.co destinations come from the redirect or the meta refresh, http(s) only")
    func shortLinkDestinations() throws {
        let link = try #require(URL(string: "https://t.co/abc123"))
        #expect(XURLPolicy.shortLinkDestination(statusCode: 301, location: "https://x.com/jack/status/20", body: nil, from: link)?.absoluteString == "https://x.com/jack/status/20")
        #expect(XURLPolicy.shortLinkDestination(statusCode: 302, location: "https://blog.example.com/a?b=1", body: nil, from: link)?.absoluteString == "https://blog.example.com/a?b=1")
        let page = #"<head><noscript><META http-equiv="refresh" content="0;URL=https://blog.example.com/post?x=1&amp;y=2"></noscript><title>https://blog.example.com/post</title></head>"#
        #expect(XURLPolicy.shortLinkDestination(statusCode: 200, location: nil, body: page, from: link)?.absoluteString == "https://blog.example.com/post?x=1&y=2")
        #expect(XURLPolicy.shortLinkDestination(statusCode: 301, location: "javascript:alert(1)", body: nil, from: link) == nil)
        #expect(XURLPolicy.shortLinkDestination(statusCode: 301, location: "https://x.com@evil.example/", body: nil, from: link) == nil)
        #expect(XURLPolicy.shortLinkDestination(statusCode: 301, location: nil, body: nil, from: link) == nil)
        #expect(XURLPolicy.shortLinkDestination(statusCode: 404, location: nil, body: "<html></html>", from: link) == nil)
        #expect(XURLPolicy.shortLinkDestination(statusCode: 200, location: nil, body: "<html>no refresh</html>", from: link) == nil)
    }

    @Test("A full window makes way for a new link column by dropping the last column, never the source")
    func columnToReplaceAtLimit() {
        let count = MinimalXColumnLayout.maxColumnsPerWindow
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: 0, count: count) == count - 1)
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: 2, count: count) == count - 1)
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: count - 2, count: count) == count - 1)
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: count - 1, count: count) == count - 2)
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: 0, count: 1) == nil)
        #expect(MinimalXColumnLayout.columnToReplace(openingFrom: 7, count: count) == nil)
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
