import Foundation

/// One open window saved at quit so the next launch can reopen it at the same pages and frame.
public struct MinimalXWindowSnapshot: Codable, Equatable, Sendable {
    /// First column's page; also the only page stored by 1.3.0 and earlier.
    public var url: String
    public var frame: String
    /// Every column's page, left to right. Absent in sessions saved by 1.3.0 and earlier.
    public var columns: [String]?
    /// Every column's tabs, left to right. Absent in sessions saved before tabs; `columns` then
    /// stands in, each page opening in the tab it belongs to.
    public var tabs: [MinimalXColumnTabs]?

    public init(url: String, frame: String, columns: [String]? = nil, tabs: [MinimalXColumnTabs]? = nil) {
        self.url = url
        self.frame = frame
        self.columns = columns
        self.tabs = tabs
    }

    /// Builds a snapshot from each column's tabs, left to right (at least one). `columns` keeps the
    /// showing page of each column so older versions can still read the session.
    public init(columnTabs: [MinimalXColumnTabs], frame: String) {
        let tabs = Array((columnTabs.isEmpty ? [MinimalXColumnTabs(page: XURLPolicy.homeURL)] : columnTabs)
            .prefix(MinimalXWindowSession.maxColumns))
        let pages = tabs.map { $0.pages[$0.active] ?? $0.activeTab.rootURL.absoluteString }
        self.init(url: pages[0], frame: frame, columns: pages, tabs: tabs)
    }

    /// Builds a snapshot from the column pages, left to right (at least one).
    public init(columnURLs: [URL], frame: String) {
        let pages = columnURLs.isEmpty ? [XURLPolicy.homeURL] : columnURLs
        self.init(
            url: pages[0].absoluteString,
            frame: frame,
            columns: pages.prefix(MinimalXWindowSession.maxColumns).map(\.absoluteString)
        )
    }

    /// The page to reopen: the saved X page, or `/home` for auth, overlay, root, external, or unreadable URLs.
    public var restorableURL: URL {
        XURLPolicy.duplicableURL(URL(string: url))
    }

    /// Tabs for every column, left to right: the saved tabs, or one tab per saved page for older sessions.
    public var restorableColumnTabs: [MinimalXColumnTabs] {
        if let tabs, !tabs.isEmpty {
            return Array(tabs.prefix(MinimalXWindowSession.maxColumns))
        }
        return restorableColumnURLs.map(MinimalXColumnTabs.init(page:))
    }

    /// Pages for every column, left to right, each made safe the same way as `restorableURL`.
    public var restorableColumnURLs: [URL] {
        guard let columns, !columns.isEmpty else { return [restorableURL] }
        return columns.prefix(MinimalXWindowSession.maxColumns).map { XURLPolicy.duplicableURL(URL(string: $0)) }
    }
}

/// Encodes and decodes the list of open windows (main window first) saved between runs.
public enum MinimalXWindowSession {
    /// Caps restored windows so a corrupted or runaway session cannot flood the screen.
    public static let maxWindows = 12
    /// Caps restored columns per window to what one window can hold.
    public static let maxColumns = MinimalXColumnLayout.maxColumnsPerWindow

    public static func encode(_ snapshots: [MinimalXWindowSnapshot]) -> Data? {
        try? JSONEncoder().encode(Array(snapshots.prefix(maxWindows)))
    }

    public static func decode(_ data: Data?) -> [MinimalXWindowSnapshot] {
        guard let data,
              let decoded = try? JSONDecoder().decode([MinimalXWindowSnapshot].self, from: data) else {
            return []
        }
        return Array(decoded.prefix(maxWindows))
    }
}
