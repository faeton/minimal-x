import Foundation

/// The three X pages a column's toolbar switcher can show as current.
public enum XPageSection: String, CaseIterable, Sendable {
    case home
    case notifications
    case search

    /// The section an X page belongs to, or nil for every other page (posts, profiles, lists, sign-in, other sites).
    public static func of(_ url: URL?) -> XPageSection? {
        guard let url, XURLPolicy.isPrimaryXWebHost(url) else { return nil }
        var path = url.path.lowercased()
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        if path == "/home" {
            return .home
        }
        if path == "/notifications" || path.hasPrefix("/notifications/") {
            return .notifications
        }
        if path == "/explore" || path.hasPrefix("/explore/") || path == "/search" {
            return .search
        }
        return nil
    }
}

/// Reads X's unread count from its page title, which X writes as "(3) Home / X".
public enum XPageTitle {
    /// Most a badge shows before switching to "99+".
    public static let maxBadgeCount = 99

    /// Text for the unread badge ("3", "20+", "99+"), or nil when the title carries no count or a count of zero.
    public static func unreadBadgeText(fromTitle title: String?) -> String? {
        guard let title, title.hasPrefix("(") else { return nil }
        let inside = title.dropFirst().prefix { $0 != ")" }
        guard inside.count < title.count - 1 else { return nil } // no closing parenthesis
        let hasPlus = inside.hasSuffix("+")
        let digits = hasPlus ? inside.dropLast() : inside
        guard !digits.isEmpty, digits.count <= 6, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
              let count = Int(digits), count > 0 else {
            return nil
        }
        if count > maxBadgeCount {
            return "\(maxBadgeCount)+"
        }
        return hasPlus ? "\(count)+" : "\(count)"
    }
}
