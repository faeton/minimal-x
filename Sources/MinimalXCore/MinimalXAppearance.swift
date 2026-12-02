import AppKit
import Foundation
import WebKit

/// User-selectable appearance for Minimal X. Defaults to `.dark`.
public enum MinimalXAppearance: String, CaseIterable, Sendable, Equatable {
    case dark
    case system
    case light

    public static let defaultAppearance: MinimalXAppearance = .dark

    public func resolveIsDark(systemIsDark: Bool) -> Bool {
        switch self {
        case .dark:
            return true
        case .light:
            return false
        case .system:
            return systemIsDark
        }
    }

    @MainActor
    public func nsAppearance() -> NSAppearance? {
        switch self {
        case .dark:
            return NSAppearance(named: .darkAqua)
        case .light:
            return NSAppearance(named: .aqua)
        case .system:
            return nil
        }
    }

    /// Detects whether macOS itself is currently set to Dark Mode (`AppleInterfaceStyle == "Dark"`).
    public static func systemPrefersDark(defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: "AppleInterfaceStyle")?.lowercased() == "dark"
    }
}

/// Manages X's `night_mode` display cookie (`0` = Light, `2` = Lights Out dark) without
/// overriding an existing user choice inside X on ordinary launches.
@MainActor
public enum XThemeCookieManager {
    public static let cookieName = "night_mode"
    public static let cookieDomain = ".x.com"
    public static let lightsOutValue = "2"
    public static let lightValue = "0"

    /// Returns true if an `x.com` `night_mode` cookie already exists.
    public static func hasNightModeCookie(in cookies: [HTTPCookie]) -> Bool {
        cookies.contains { cookie in
            guard cookie.name == cookieName else { return false }
            let domain = cookie.domain.lowercased()
            return domain == "x.com" || domain == ".x.com" || domain.hasSuffix(".x.com")
        }
    }

    /// Constructs a persistent HTTPS `night_mode` cookie for `.x.com`.
    public static func makeNightModeCookie(value: String, now: Date = Date()) -> HTTPCookie? {
        HTTPCookie(properties: [
            .domain: cookieDomain,
            .path: "/",
            .name: cookieName,
            .value: value,
            .secure: "TRUE",
            .expires: now.addingTimeInterval(365 * 24 * 60 * 60),
        ])
    }

    /// Seeds `night_mode=2` only when no `night_mode` cookie exists for `x.com` and the resolved theme is dark.
    /// Never overwrites an existing cookie set by X or the user.
    @discardableResult
    public static func seedNightModeCookieIfMissing(
        in store: WKHTTPCookieStore,
        resolvedDark: Bool
    ) async -> Bool {
        guard resolvedDark else {
            return false
        }
        let existing = await store.allCookies()
        guard !hasNightModeCookie(in: existing) else {
            return false
        }
        guard let cookie = makeNightModeCookie(value: lightsOutValue) else {
            return false
        }
        await store.setCookie(cookie)
        return true
    }

    /// Explicitly sets `night_mode` when the user changes Appearance in Minimal X's menu
    /// or when the OS theme changes in System mode.
    public static func writeNightModeCookie(
        in store: WKHTTPCookieStore,
        resolvedDark: Bool
    ) async {
        let value = resolvedDark ? lightsOutValue : lightValue
        guard let cookie = makeNightModeCookie(value: value) else {
            return
        }
        await store.setCookie(cookie)
    }
}
