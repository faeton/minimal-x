import Foundation

/// One open window saved at quit so the next launch can reopen it at the same page and frame.
public struct MinimalXWindowSnapshot: Codable, Equatable, Sendable {
    public var url: String
    public var frame: String

    public init(url: String, frame: String) {
        self.url = url
        self.frame = frame
    }

    /// The page to reopen: the saved X page, or `/home` for auth, overlay, root, external, or unreadable URLs.
    public var restorableURL: URL {
        XURLPolicy.duplicableURL(URL(string: url))
    }
}

/// Encodes and decodes the list of open windows (main window first) saved between runs.
public enum MinimalXWindowSession {
    /// Caps restored windows so a corrupted or runaway session cannot flood the screen.
    public static let maxWindows = 12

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
