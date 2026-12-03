import Foundation

/// A validated X URL ready for sharing, copying, or opening in Safari.
public struct XShareTarget: Equatable, Sendable {
    public let url: URL
    public let isPost: Bool

    public init(url: URL, isPost: Bool) {
        self.url = url
        self.isPost = isPost
    }
}

/// Pure policy deciding which X URLs can be shared from context menus or the column More menu.
public enum XSharePolicy {
    /// Picks the right-clicked post when valid, otherwise falls back to the active page.
    /// Auth, challenge, settings, root, compose, external, and blocked pages return `nil`.
    public static func shareTarget(contextPost: URL?, currentPage: URL?) -> XShareTarget? {
        if let contextPost, XPhotoViewerRequest.isPostURL(contextPost) {
            return XShareTarget(url: contextPost, isPost: true)
        }
        return shareablePage(for: currentPage)
    }

    /// Returns a shareable target for a page URL, normalizing photo/video overlays to their post URL.
    public static func shareablePage(for url: URL?) -> XShareTarget? {
        guard let url else { return nil }
        switch XURLPolicy.classify(url) {
        case .minimalThread:
            return XShareTarget(url: url, isPost: true)
        case .minimalHome, .minimalBrowse:
            return XShareTarget(url: url, isPost: false)
        case .overlayOnX:
            if let postURL = normalizedPostURL(fromMediaOverlay: url) {
                return XShareTarget(url: postURL, isPost: true)
            }
            return nil
        case .authOrChallenge, .standardX, .external, .blocked:
            return nil
        }
    }

    /// Converts `https://x.com/<handle>/status/<id>/(photo|video)/<n>` into `https://x.com/<handle>/status/<id>`.
    public static func normalizedPostURL(fromMediaOverlay url: URL) -> URL? {
        guard XURLPolicy.isPrimaryXWebHost(url) else { return nil }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 5,
              parts[1].lowercased() == "status",
              (parts[3].lowercased() == "photo" || parts[3].lowercased() == "video"),
              let candidate = URL(string: "https://x.com/\(parts[0])/status/\(parts[2])"),
              XPhotoViewerRequest.isPostURL(candidate) else {
            return nil
        }
        return candidate
    }
}

/// Pure policy deciding which active X pages are offered via macOS Handoff (`NSUserActivityTypeBrowsingWeb`).
public enum XHandoffPolicy {
    /// Offers the active column's post, profile, or X page to nearby Apple devices.
    /// Sign-in, auth, challenge, settings, root, compose, external, and blocked pages are never offered.
    public static func handoffURL(for currentURL: URL?) -> URL? {
        XSharePolicy.shareablePage(for: currentURL)?.url
    }
}
