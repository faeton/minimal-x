import Foundation

/// Resolves an honest Safari-aligned `applicationNameForUserAgent` token for macOS `WKWebView`.
///
/// Default `WKWebView` omits `Version/... Safari/605.1.15`, which can trigger unsupported-browser
/// screens on X while running the exact same WebKit engine as Safari.
public enum UserAgentProvider {
    public static let defaultSafariPlistPath = "/Applications/Safari.app/Contents/Info.plist"
    public static let fallbackSafariVersion = "18.0"

    /// Returns `Version/<version> Safari/605.1.15` using the installed Safari version when available.
    public static func safariApplicationNameForUserAgent(
        safariPlistURL: URL = URL(fileURLWithPath: defaultSafariPlistPath)
    ) -> String {
        if let data = try? Data(contentsOf: safariPlistURL),
           let version = parseSafariVersion(fromPlistData: data) {
            return formatApplicationName(safariVersion: version)
        }
        return formatApplicationName(safariVersion: fallbackSafariVersion)
    }

    /// Parses and validates `CFBundleShortVersionString` from a Safari `Info.plist` payload.
    public static func parseSafariVersion(fromPlistData data: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any],
        let rawVersion = plist["CFBundleShortVersionString"] as? String else {
            return nil
        }

        let trimmed = rawVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidVersionString(trimmed) else {
            return nil
        }
        return trimmed
    }

    /// Formats the `applicationNameForUserAgent` suffix for a validated version string.
    public static func formatApplicationName(safariVersion: String) -> String {
        let sanitized = isValidVersionString(safariVersion)
            ? safariVersion
            : fallbackSafariVersion
        return "Version/\(sanitized) Safari/605.1.15"
    }

    private static func isValidVersionString(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber)
        }
    }
}
