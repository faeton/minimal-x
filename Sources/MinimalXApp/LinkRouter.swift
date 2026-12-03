import AppKit
import MinimalXCore
import OSLog

/// Opens links outside Minimal X, and finds where `t.co` links lead.
enum LinkRouter {
    private static let logger = Logger(subsystem: "local.minimalx.app", category: "Links")
    @MainActor private static var lastOpenedFromX: (url: URL, at: Date)?
    private static let repeatWindow: TimeInterval = 10

    /// A link clicked on an X page that WebKit sent outside: other sites go to the browser; a `t.co`
    /// link is resolved first, and opens through `openInColumn` when it leads back to X.
    @MainActor
    static func openFromX(_ url: URL, openInColumn: @escaping @MainActor (URL) -> Void) {
        // A page that keeps sending the same link out must not open the browser again and again.
        if let last = lastOpenedFromX, last.url == url, Date().timeIntervalSince(last.at) < repeatWindow {
            logger.notice("Same link sent outside again within \(Int(repeatWindow)) s; ignored")
            return
        }
        lastOpenedFromX = (url, Date())
        guard XURLPolicy.isOutboundShortener(url) else {
            openOutside(url)
            return
        }
        Task { @MainActor in
            let destination = await destination(ofShortLink: url)
            if let destination, let page = XURLPolicy.xPage(for: destination) {
                openInColumn(page)
            } else {
                // Unknown (slow or failed lookup) or another site: the browser follows t.co itself.
                openOutside(destination ?? url)
            }
        }
    }

    /// Where a `t.co` link leads, read from t.co's answer without following it. Nil when t.co does not
    /// answer in time or says nothing usable.
    static func destination(ofShortLink url: URL) async -> URL? {
        guard XURLPolicy.isOutboundShortener(url) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpShouldHandleCookies = false
        do {
            let (data, response) = try await shortLinkSession.data(for: request, delegate: StopAtFirstRedirect())
            guard let http = response as? HTTPURLResponse else { return nil }
            let body = String(data: data.prefix(16 * 1024), encoding: .utf8)
            return XURLPolicy.shortLinkDestination(
                statusCode: http.statusCode,
                location: http.value(forHTTPHeaderField: "Location"),
                body: body,
                from: url
            )
        } catch {
            logger.notice("t.co lookup failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static let shortLinkSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    /// Opens `url` in its usual app (the browser for web pages).
    static func openOutside(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

/// Lets a `t.co` lookup read the redirect instead of loading the destination.
private final class StopAtFirstRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
