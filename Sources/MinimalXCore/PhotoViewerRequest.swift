import CoreGraphics
import Foundation

/// One photo of a post, as the page reported it.
public struct XPhoto: Equatable, Sendable {
    /// The size X already loaded in the timeline; shown at once while the full size loads.
    public let previewURL: URL
    /// The largest size X serves for the photo.
    public let fullURL: URL
    /// The description the author wrote, if any.
    public let altText: String?
    /// Where the photo's thumbnail sits in the page, in CSS pixels from the viewport's top-left.
    public let pageRect: CGRect

    public init(previewURL: URL, fullURL: URL, altText: String?, pageRect: CGRect) {
        self.previewURL = previewURL
        self.fullURL = fullURL
        self.altText = altText
        self.pageRect = pageRect
    }
}

/// A click on a post's photo, to show in the native viewer instead of X's overlay.
///
/// The page is not trusted: only `https://pbs.twimg.com/media/…` images and an X post link are
/// accepted, so a page message can never make the app fetch or open anything else.
public struct XPhotoViewerRequest: Equatable, Sendable {
    /// Most photos accepted from one post. X's carousel holds more than the classic grid's four.
    public static let maxPhotos = 20

    public let postURL: URL
    public let photos: [XPhoto]
    public let startIndex: Int

    public init(postURL: URL, photos: [XPhoto], startIndex: Int) {
        self.postURL = postURL
        self.photos = photos
        self.startIndex = startIndex
    }

    /// Reads the bridge's `openPhotos` message. Nil when the post link or the clicked photo is not a
    /// plain X post photo. Another photo of the post that fails the checks is left out, not fatal.
    public static func parse(_ body: [String: Any]) -> XPhotoViewerRequest? {
        guard body["kind"] as? String == "openPhotos",
              let post = (body["post"] as? String).flatMap(URL.init(string:)),
              isPostURL(post),
              let items = body["photos"] as? [[String: Any]],
              (1...maxPhotos).contains(items.count) else {
            return nil
        }
        let rawIndex = (body["index"] as? Int) ?? Int(number(body["index"]))
        let clicked = min(max(0, rawIndex), items.count - 1)
        var photos: [XPhoto] = []
        var startIndex: Int?
        for (offset, item) in items.enumerated() {
            guard let photo = photo(from: item) else {
                if offset == clicked { return nil }
                continue
            }
            if offset == clicked { startIndex = photos.count }
            photos.append(photo)
        }
        guard let startIndex else { return nil }
        return XPhotoViewerRequest(postURL: post, photos: photos, startIndex: startIndex)
    }

    private static func photo(from item: [String: Any]) -> XPhoto? {
        guard let preview = (item["url"] as? String).flatMap(URL.init(string:)),
              XMediaURL.isPhoto(preview),
              let full = XMediaURL.fullSize(preview) else {
            return nil
        }
        let alt = (item["alt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return XPhoto(
            previewURL: preview,
            fullURL: full,
            altText: (alt?.isEmpty ?? true) || alt == "Image" ? nil : alt,
            pageRect: CGRect(
                x: number(item["x"]),
                y: number(item["y"]),
                width: max(0, number(item["w"])),
                height: max(0, number(item["h"]))
            )
        )
    }

    /// `https://x.com/<handle>/status/<id>` (or twitter.com) and nothing more.
    public static func isPostURL(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.port == nil,
              let host = url.host?.lowercased(),
              ["x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.x.com", "mobile.twitter.com"].contains(host) else {
            return false
        }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 3, parts[1] == "status",
              (1...15).contains(parts[0].count),
              parts[0].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
              parts[0].allSatisfy(\.isASCII),
              !parts[2].isEmpty, parts[2].allSatisfy(\.isNumber), parts[2].allSatisfy(\.isASCII) else {
            return false
        }
        return true
    }

    private static func number(_ value: Any?) -> CGFloat {
        switch value {
        case let value as Double where value.isFinite: return CGFloat(value)
        case let value as Int: return CGFloat(value)
        case let value as NSNumber: return CGFloat(value.doubleValue)
        default: return 0
        }
    }
}

/// X's photo URLs: `https://pbs.twimg.com/media/<id>?format=jpg&name=small` (or the older
/// `…/media/<id>.jpg?name=small`).
public enum XMediaURL {
    public static let host = "pbs.twimg.com"
    /// X's largest served size; it never upscales past the original.
    public static let fullSizeName = "4096x4096"
    /// Up to 2048 pixels on the long side: sharp on screen and quick to fetch, so the viewer opens on it.
    public static let largeSizeName = "large"

    public static func isPhoto(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host?.lowercased() == host, url.user == nil, url.port == nil else {
            return false
        }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0] == "media" else { return false }
        let id = mediaID(fromLastComponent: String(parts[1]))
        return !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    /// The same photo at `name` size, keeping its format.
    public static func sized(_ url: URL, name: String) -> URL? {
        guard isPhoto(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = (components.queryItems ?? []).filter { $0.name == "format" }
        if items.isEmpty, let ext = pathExtension(url) {
            // Older form: the format is the path extension.
            items.append(URLQueryItem(name: "format", value: ext))
            components.path = "/media/" + mediaID(fromLastComponent: url.lastPathComponent)
        }
        items.append(URLQueryItem(name: "name", value: name))
        components.queryItems = items
        components.fragment = nil
        return components.url
    }

    public static func fullSize(_ url: URL) -> URL? {
        sized(url, name: fullSizeName)
    }

    public static func large(_ url: URL) -> URL? {
        sized(url, name: largeSizeName)
    }

    /// The size a photo URL asks for (`small`, `large`, `4096x4096`…), or `orig` when it names none.
    public static func sizeName(of url: URL) -> String {
        let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "name" }?.value ?? ""
        let safe = !name.isEmpty && name.count <= 16 && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return safe ? name.lowercased() : "orig"
    }

    /// A cache file name that keeps each size of a photo apart: `<id>-<size>.<format>`.
    public static func cacheFileName(for url: URL) -> String {
        let name = fileName(for: url)
        guard let dot = name.lastIndex(of: ".") else { return name }
        return name[..<dot] + "-" + sizeName(of: url) + name[dot...]
    }

    /// A file name for saving: the media id plus its format (`jpg` when unknown).
    public static func fileName(for url: URL) -> String {
        let id = mediaID(fromLastComponent: url.lastPathComponent)
        let format = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "format" }?.value
            ?? pathExtension(url)
            ?? "jpg"
        let safeFormat = ["jpg", "jpeg", "png", "webp", "gif"].contains(format.lowercased()) ? format.lowercased() : "jpg"
        return (id.isEmpty ? "photo" : id) + "." + safeFormat
    }

    private static func mediaID(fromLastComponent component: String) -> String {
        guard let dot = component.firstIndex(of: ".") else { return component }
        return String(component[..<dot])
    }

    private static func pathExtension(_ url: URL) -> String? {
        let ext = url.pathExtension
        return ext.isEmpty ? nil : ext.lowercased()
    }
}

/// The loading picture Quick Look shows until a photo arrives.
public enum XPhotoPlaceholder {
    /// Pixels on its long side: about the size Quick Look will give the real photo, so the window
    /// barely changes when it arrives.
    public static let longSide: CGFloat = 1200
    /// The shape is the photo's as shown in the page, kept between 1:3 and 3:1; 4:3 when unknown.
    public static func size(for pageRect: CGRect) -> CGSize {
        var aspect: CGFloat = 4.0 / 3.0
        if pageRect.width > 1, pageRect.height > 1 {
            aspect = min(3, max(1.0 / 3.0, pageRect.width / pageRect.height))
        }
        // The short side snaps to 50 px steps, so a handful of loading pictures serve every photo.
        let shortSide = max(50, ((longSide / max(aspect, 1 / aspect)) / 50).rounded() * 50)
        return aspect >= 1
            ? CGSize(width: longSide, height: shortSide)
            : CGSize(width: shortSide, height: longSide)
    }
}
