import Foundation

/// High-level route classification for URLs encountered by the Minimal X browser shell.
public enum XRouteKind: String, Sendable, Equatable {
    /// Authenticated or candidate home feed route (`https://x.com/home` or `https://twitter.com/home`).
    case minimalHome
    /// Single-post thread route (`https://x.com/<handle>/status/<digits>`) eligible for minimal reading without hiding reply composer.
    case minimalThread
    /// Other logged-in X browsing routes (profiles, explore, search, bookmarks, notifications) that keep the left panel hidden in Minimal mode.
    case minimalBrowse
    /// In-page modal/overlay routes (`/photo/N`, `/video/N`, `/compose/*`, `/i/display`) that preserve existing minimal state.
    case overlayOnX
    /// Sign-in, sign-out, account access, consent, OAuth, or anti-bot challenge routes.
    case authOrChallenge
    /// Non-minimal X routes where native X navigation must stay intact (root `/` landing, `/settings/*`, subdomains).
    case standardX
    /// Outbound links (including `t.co`) and non-X web destinations that should open in the default browser.
    case external
    /// Disallowed or unsafe top-level schemes (for example `file:`, `javascript:`, `data:`).
    case blocked
}

/// Top-level or subframe navigation policy decision.
public enum XNavigationDecision: Sendable, Equatable {
    case allowInApp
    case openExternally(URL)
    case cancel
}

/// Policy decision for `WKUIDelegate.webView(_:createWebViewWith:for:windowFeatures:)`.
public enum XPopupDecision: Sendable, Equatable {
    /// Sign-in and blank popups: a real popup window that keeps `window.opener` (OAuth needs it).
    case createPopupWindow
    /// Ordinary X pages (Open Link in New Window, `target=_blank`): shown as a new column instead.
    case openInNewColumn(URL)
    case openExternally(URL)
    case cancel
}

/// Pure, deterministic origin, route, and popup navigation policy for Minimal X.
public enum XURLPolicy {
    public static let homeURL = URL(string: "https://x.com/home")!
    public static let notificationsURL = URL(string: "https://x.com/notifications")!
    /// X's standard search page (search box, trends, and topic tabs).
    public static let searchURL = URL(string: "https://x.com/explore")!

    /// URL a duplicated window opens: the current in-app X page, or `/home` for auth, overlay, external, or missing pages.
    public static func duplicableURL(_ url: URL?) -> URL {
        guard let url else { return homeURL }
        switch classify(url) {
        case .minimalHome, .minimalThread, .minimalBrowse, .standardX:
            return (url.path.isEmpty || url.path == "/") ? homeURL : url
        case .authOrChallenge, .overlayOnX, .external, .blocked:
            return homeURL
        }
    }

    private static let exactHomeHosts: Set<String> = [
        "x.com",
        "www.x.com",
        "mobile.x.com",
        "twitter.com",
        "www.twitter.com",
        "mobile.twitter.com",
    ]

    private static let authHostDomains: [(domain: String, allowSubdomains: Bool)] = [
        ("accounts.google.com", false),
        ("accounts.youtube.com", false),
        ("appleid.apple.com", false),
        ("idmsa.apple.com", false),
        ("arkoselabs.com", true),
        ("funcaptcha.com", true),
        ("challenges.cloudflare.com", false),
    ]

    private static let authPathPrefixes: [String] = [
        "/login",
        "/logout",
        "/i/flow",
        "/i/jf",
        "/account",
        "/i/oauth2",
        "/oauth",
        "/sessions",
    ]

    /// Normalizes a hostname by lowercasing and stripping a single trailing DNS root dot.
    public static func normalizedHost(for url: URL) -> String? {
        guard let rawHost = url.host, !rawHost.isEmpty else {
            return nil
        }
        var host = rawHost.lowercased()
        if host.hasSuffix(".") {
            host.removeLast()
        }
        return host.isEmpty ? nil : host
    }

    /// Checks exact host or dot-boundary subdomain match.
    public static func matchesDomain(
        _ host: String,
        domain: String,
        allowSubdomains: Bool
    ) -> Bool {
        if host == domain {
            return true
        }
        guard allowSubdomains else {
            return false
        }
        return host.hasSuffix("." + domain)
    }

    /// Returns true only for HTTPS URLs on `x.com` or `twitter.com` (and their subdomains) with no userinfo.
    public static func isXOrigin(_ url: URL) -> Bool {
        guard hasSafeHTTPSOrigin(url), let host = normalizedHost(for: url) else {
            return false
        }
        return matchesDomain(host, domain: "x.com", allowSubdomains: true)
            || matchesDomain(host, domain: "twitter.com", allowSubdomains: true)
    }

    /// Title for a JavaScript alert, confirm, or prompt: "X" only when an X page asked,
    /// otherwise the asking site's host, so an embedded third-party frame cannot pose as X.
    public static func dialogTitle(forFrameOrigin protocolName: String, host: String) -> String {
        let scheme = protocolName.lowercased()
        let cleanHost = host.lowercased()
        if scheme == "https", !cleanHost.isEmpty,
           matchesDomain(cleanHost, domain: "x.com", allowSubdomains: true)
            || matchesDomain(cleanHost, domain: "twitter.com", allowSubdomains: true) {
            return "X"
        }
        return cleanHost.isEmpty ? "This page says" : "\(cleanHost) says"
    }

    /// Returns true only for primary web hosts where the home timeline runs.
    public static func isPrimaryXWebHost(_ url: URL) -> Bool {
        guard hasSafeHTTPSOrigin(url), let host = normalizedHost(for: url) else {
            return false
        }
        return exactHomeHosts.contains(host)
    }

    /// Returns true for recognized HTTPS OAuth or anti-bot challenge hosts.
    public static func isRecognizedAuthHost(_ url: URL) -> Bool {
        guard hasSafeHTTPSOrigin(url), let host = normalizedHost(for: url) else {
            return false
        }
        return authHostDomains.contains { entry in
            matchesDomain(host, domain: entry.domain, allowSubdomains: entry.allowSubdomains)
        }
    }

    /// Returns true for X's outbound shortener host (`t.co`).
    public static func isOutboundShortener(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = normalizedHost(for: url) else {
            return false
        }
        return host == "t.co"
    }

    /// Classifies a URL for route gating and navigation decisions.
    public static func classify(_ url: URL) -> XRouteKind {
        guard let scheme = url.scheme?.lowercased() else {
            return .blocked
        }

        if scheme == "mailto" {
            return .external
        }

        guard scheme == "https" || scheme == "http" else {
            return .blocked
        }

        // Reject embedded credentials (e.g. https://x.com@evil.example) as unsafe.
        if url.user != nil || url.password != nil {
            return .blocked
        }

        guard normalizedHost(for: url) != nil else {
            return .blocked
        }

        if isOutboundShortener(url) {
            return .external
        }

        if scheme == "https" {
            if isRecognizedAuthHost(url) {
                return .authOrChallenge
            }
            if isXOrigin(url) {
                let path = normalizedPath(for: url)
                if isAuthPath(path) {
                    return .authOrChallenge
                }
                if isPrimaryXWebHost(url) {
                    if path == "/home" {
                        return .minimalHome
                    }
                    if isSingleThreadPath(path) {
                        return .minimalThread
                    }
                    if isOverlayPath(path) {
                        return .overlayOnX
                    }
                    if path == "/" || isSettingsPath(path) {
                        return .standardX
                    }
                    return .minimalBrowse
                }
                return .standardX
            }
        }

        return .external
    }

    /// Returns true if minimal presentation is eligible for this URL before DOM safety checks.
    public static func isMinimalModeEligible(url: URL?) -> Bool {
        guard let url else { return false }
        switch classify(url) {
        case .minimalHome, .minimalThread, .minimalBrowse:
            return true
        case .overlayOnX, .authOrChallenge, .standardX, .external, .blocked:
            return false
        }
    }

    /// Returns true strictly for the `/home` timeline route.
    public static func isHomeFeed(url: URL?) -> Bool {
        guard let url else { return false }
        return classify(url) == .minimalHome
    }

    /// Returns true for non-auth X browsing routes where trackpad pull-to-refresh is safe.
    public static func isPullToRefreshEligible(url: URL?) -> Bool {
        guard let url else { return false }
        switch classify(url) {
        case .minimalHome, .minimalThread, .minimalBrowse, .standardX:
            return true
        case .overlayOnX, .authOrChallenge, .external, .blocked:
            return false
        }
    }

    /// Decides whether a navigation action should stay in-app, open in the system browser, or be canceled.
    public static func decideNavigation(
        url: URL?,
        isMainFrame: Bool,
        isPopupWindow: Bool
    ) -> XNavigationDecision {
        // Never block subframe loads (Arkose, Cloudflare, media embeds, OAuth iframes).
        if !isMainFrame {
            return .allowInApp
        }

        guard let url else {
            return .cancel
        }

        if isAboutBlank(url) {
            return .allowInApp
        }

        switch classify(url) {
        case .minimalHome, .minimalThread, .minimalBrowse, .overlayOnX, .standardX, .authOrChallenge:
            return .allowInApp
        case .external:
            if isPopupWindow, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
                return .openExternally(url)
            }
            return .openExternally(url)
        case .blocked:
            return .cancel
        }
    }

    /// Decides how to handle a `window.open` / `target="_blank"` request from `WKUIDelegate`.
    public static func decidePopup(destinationURL: URL?) -> XPopupDecision {
        guard let destinationURL else {
            // `window.open("")` with no initial URL is standard for OAuth popups.
            return .createPopupWindow
        }

        if isAboutBlank(destinationURL) {
            return .createPopupWindow
        }

        switch classify(destinationURL) {
        case .authOrChallenge:
            return .createPopupWindow
        case .minimalHome, .minimalThread, .minimalBrowse, .overlayOnX, .standardX:
            return .openInNewColumn(destinationURL)
        case .external:
            return .openExternally(destinationURL)
        case .blocked:
            return .cancel
        }
    }

    private static func hasSafeHTTPSOrigin(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else {
            return false
        }
        return url.user == nil && url.password == nil
    }

    private static func isAboutBlank(_ url: URL) -> Bool {
        url.absoluteString.lowercased() == "about:blank"
    }

    private static func normalizedPath(for url: URL) -> String {
        var path = url.path.lowercased()
        if path.isEmpty {
            return "/"
        }
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    private static func isAuthPath(_ normalizedPath: String) -> Bool {
        authPathPrefixes.contains { prefix in
            normalizedPath == prefix || normalizedPath.hasPrefix(prefix + "/")
        }
    }

    private static func isSettingsPath(_ normalizedPath: String) -> Bool {
        normalizedPath == "/settings" || normalizedPath.hasPrefix("/settings/")
    }

    private static func isValidHandle(_ segment: Substring) -> Bool {
        guard !segment.isEmpty, segment.count <= 15 else { return false }
        return segment.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_")
        }
    }

    private static func isDigits(_ segment: Substring) -> Bool {
        !segment.isEmpty && segment.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Matches `/<handle>/status/<digits>` with no additional sub-route.
    private static func isSingleThreadPath(_ normalizedPath: String) -> Bool {
        let parts = normalizedPath.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 3 else { return false }
        return isValidHandle(parts[0]) && parts[1] == "status" && isDigits(parts[2])
    }

    /// Matches X modal/overlay routes that keep the underlying feed mounted (`photo/N`, `video/N`, `compose/*`, `i/display`).
    private static func isOverlayPath(_ normalizedPath: String) -> Bool {
        if normalizedPath == "/compose" || normalizedPath.hasPrefix("/compose/") {
            return true
        }
        if normalizedPath == "/i/display" || normalizedPath == "/i/keyboard_shortcuts" {
            return true
        }
        let parts = normalizedPath.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count == 5,
           isValidHandle(parts[0]),
           parts[1] == "status",
           isDigits(parts[2]),
           (parts[3] == "photo" || parts[3] == "video"),
           isDigits(parts[4]) {
            return true
        }
        return false
    }
}
