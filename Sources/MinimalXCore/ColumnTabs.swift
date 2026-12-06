import Foundation

extension XPageSection {
    /// The page a tab opens at, and returns to when its root needs reloading.
    public var rootURL: URL {
        switch self {
        case .home: return XURLPolicy.homeURL
        case .grok: return XURLPolicy.grokURL
        case .notifications: return XURLPolicy.notificationsURL
        case .search: return XURLPolicy.searchURL
        }
    }

    /// The tab a page opens in: its own section, or Home for every other page (posts, profiles, lists).
    public static func tab(for url: URL?) -> XPageSection {
        of(url) ?? .home
    }

    /// The page a new column or window copying `url` opens at. Grok, Notifications and Search are one shared
    /// page app-wide, so a copy of either opens at Home instead of taking that page from its column.
    public static func pageForCopy(of url: URL?) -> URL {
        let safe = XURLPolicy.duplicableURL(url)
        return tab(for: safe) == .home ? safe : XURLPolicy.homeURL
    }

    /// True when a tab's page is not a usable signed-in X page (nothing loaded, signed out, sign-in
    /// or challenge flow), so showing the tab should load its root again.
    public static func needsRootReload(_ url: URL?) -> Bool {
        guard let url else { return true }
        switch XURLPolicy.classify(url) {
        case .authOrChallenge, .external, .blocked:
            return true
        case .standardX:
            return url.path.isEmpty || url.path == "/"
        case .minimalHome, .minimalThread, .minimalBrowse, .overlayOnX:
            return false
        }
    }
}

extension XPageSection {
    /// True for X pages a new column can show by taking over the hidden, already loaded Home page
    /// and moving it there through X's own router: Home, posts, profiles, lists. Sign-in, settings,
    /// overlays, the shared Notifications and Search pages, and other sites start a page of their own.
    public static func opensInLoadedPage(_ url: URL?) -> Bool {
        guard let url else { return false }
        switch XURLPolicy.classify(url) {
        case .minimalHome, .minimalThread, .minimalBrowse:
            return tab(for: url) == .home
        case .standardX, .overlayOnX, .authOrChallenge, .external, .blocked:
            return false
        }
    }
}

/// One column's tabs, saved between runs: which tab was showing and the page each opened tab was on.
/// Tabs that were never opened are absent and open at their root on first use.
public struct MinimalXColumnTabs: Codable, Equatable, Sendable {
    public var active: String
    public var pages: [String: String]

    public init(active: XPageSection, pages: [XPageSection: URL]) {
        self.active = active.rawValue
        var stored: [String: String] = [:]
        for (tab, url) in pages {
            stored[tab.rawValue] = url.absoluteString
        }
        self.pages = stored
    }

    /// A column showing one page, in the tab that page belongs to.
    public init(page: URL) {
        let tab = XPageSection.tab(for: page)
        self.init(active: tab, pages: [tab: page])
    }

    public var activeTab: XPageSection {
        XPageSection(rawValue: active) ?? .home
    }

    /// Pages to reopen per tab, made safe the same way as a window's saved page. A page that is not
    /// safe to reopen (sign-in, overlay, other site) falls back to its tab's root. The active tab
    /// always has a page.
    public var restorablePages: [XPageSection: URL] {
        var result: [XPageSection: URL] = [:]
        for (key, value) in pages {
            guard let tab = XPageSection(rawValue: key) else { continue }
            let safe = XURLPolicy.duplicableURL(URL(string: value))
            result[tab] = (safe == XURLPolicy.homeURL && tab != .home) ? tab.rootURL : safe
        }
        if result[activeTab] == nil {
            result[activeTab] = activeTab.rootURL
        }
        return result
    }
}

/// When an opened Notifications tab reloads on its own. Home never reloads by itself.
public enum NotificationsRefreshPolicy {
    /// Five minutes between quiet reloads.
    public static let interval: TimeInterval = 5 * 60

    /// A hidden Notifications tab reloads once its page is this old, but only while it is on the
    /// notifications list itself (never while you left it on a post) and not already loading.
    public static func shouldRefreshInBackground(
        lastLoadedAt: Date,
        now: Date,
        isVisible: Bool,
        url: URL?,
        isLoading: Bool
    ) -> Bool {
        guard !isVisible, !isLoading, XPageSection.of(url) == .notifications else { return false }
        return now.timeIntervalSince(lastLoadedAt) >= interval
    }

    /// Showing the Notifications tab reloads it when it is stale on the list, or not a usable page.
    public static func shouldRefreshOnShow(lastLoadedAt: Date, now: Date, url: URL?) -> Bool {
        if XPageSection.needsRootReload(url) { return true }
        guard XPageSection.of(url) == .notifications else { return false }
        return now.timeIntervalSince(lastLoadedAt) >= interval
    }
}
