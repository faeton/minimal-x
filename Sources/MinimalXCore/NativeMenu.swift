import CoreGraphics
import Foundation

/// One item of X's post menu, as the bridge read it.
public struct XNativeMenuItem: Equatable, Sendable {
    public let title: String
    /// X's `data-testid` for the item, when it has one (`block`, `report`, `retweetConfirm`…).
    public let testID: String?
    public let isEnabled: Bool

    public init(title: String, testID: String? = nil, isEnabled: Bool = true) {
        self.title = title
        self.testID = testID
        self.isEnabled = isEnabled
    }

    /// The SF Symbol for an item the app knows, or nil.
    public var symbolName: String? { XNativeMenuIcons.symbol(testID: testID, title: title) }

    /// X's "Copy link" item (English title, like the icons). X's web copy does not reach the Mac
    /// clipboard when the item is picked from the native menu, so the app copies the link itself.
    public var isCopyLink: Bool { title.lowercased().hasPrefix("copy link") }
}

/// X's ⋯, Repost or Share menu, hidden in the page, for the app to show as a native menu.
public struct XNativeMenuRequest: Equatable, Sendable {
    public let id: String
    public let items: [XNativeMenuItem]
    /// The button that opened the menu, in page (CSS) pixels from the top-left of the view.
    public let anchor: CGRect
    public let viewportWidth: CGFloat
    /// The post's Share menu (the app adds Open Post in Safari to it).
    public let isShareMenu: Bool
    /// The post the menu belongs to, when the bridge found its link.
    public let postURL: URL?

    public init(
        id: String,
        items: [XNativeMenuItem],
        anchor: CGRect,
        viewportWidth: CGFloat,
        isShareMenu: Bool = false,
        postURL: URL? = nil
    ) {
        self.id = id
        self.items = items
        self.anchor = anchor
        self.viewportWidth = viewportWidth
        self.isShareMenu = isShareMenu
        self.postURL = postURL
    }

    /// The link the app puts on the clipboard after `choice` was picked: the post's own link when the
    /// item is X's Copy link, nil otherwise (or when the post's link is unknown).
    public func linkToCopy(forChoice choice: Int?) -> URL? {
        guard let choice, items.indices.contains(choice), items[choice].isCopyLink else { return nil }
        return postURL
    }

    /// A button in the right half of the page (the ⋯ button) gets the menu's right edge under it,
    /// as X does; others get its left edge.
    public var alignsRight: Bool { anchor.midX > viewportWidth / 2 }

    static let maxItems = 40
    static let maxTitleLength = 200

    /// Nil for anything malformed: the bridge then shows X's own menu.
    public static func parse(_ body: [String: Any]) -> XNativeMenuRequest? {
        guard let id = body["id"] as? String, !id.isEmpty, id.count <= 100,
              let rawItems = body["items"] as? [[String: Any]],
              (1...maxItems).contains(rawItems.count),
              let anchor = body["anchor"] as? [String: Any],
              let x = number(anchor["x"]), let y = number(anchor["y"]),
              let width = number(anchor["width"]), let height = number(anchor["height"]),
              width >= 0, height >= 0,
              let viewportWidth = number(body["viewportWidth"]), viewportWidth > 0 else {
            return nil
        }
        var items: [XNativeMenuItem] = []
        for raw in rawItems {
            guard let title = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, title.count <= maxTitleLength else {
                return nil
            }
            let testID = (raw["testid"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            items.append(XNativeMenuItem(title: title, testID: testID, isEnabled: raw["disabled"] as? Bool != true))
        }
        let postURL = (body["post"] as? String).flatMap(URL.init(string:)).flatMap {
            XPhotoViewerRequest.isPostURL($0) ? $0 : nil
        }
        return XNativeMenuRequest(
            id: id,
            items: items,
            anchor: CGRect(x: x, y: y, width: width, height: height),
            viewportWidth: viewportWidth,
            isShareMenu: body["menu"] as? String == "share",
            postURL: postURL
        )
    }

    private static func number(_ value: Any?) -> CGFloat? {
        guard let value = value as? NSNumber else { return nil }
        let double = value.doubleValue
        return double.isFinite ? CGFloat(double) : nil
    }
}

/// SF Symbols for the post menu items the app knows. X's test ids come first (they do not change
/// with the language); English titles cover the rest. Unknown items get no icon.
public enum XNativeMenuIcons {
    static let byTestID: [String: String] = [
        "block": "nosign",
        "unblock": "nosign",
        "report": "flag",
        "reportEUIllegalContentDSA": "flag",
        "tweetEngagements": "chart.bar",
        "retweetConfirm": "arrow.2.squarepath",
        "unretweetConfirm": "arrow.uturn.backward",
    ]

    /// Title prefixes, checked in order (so "Unfollow" is matched before "Follow").
    static let byTitlePrefix: [(String, String)] = [
        ("not interested", "hand.thumbsdown"),
        ("unfollow", "person.badge.minus"),
        ("follow", "person.badge.plus"),
        ("subscribe", "star"),
        ("add/remove", "list.bullet"),
        ("unmute", "speaker.wave.2"),
        ("mute this conversation", "bell.slash"),
        ("mute", "speaker.slash"),
        ("unblock", "nosign"),
        ("block", "nosign"),
        ("view post", "chart.bar"),
        ("embed", "chevron.left.forwardslash.chevron.right"),
        ("edit image", "wand.and.stars"),
        ("report", "flag"),
        ("request community note", "text.bubble"),
        ("undo repost", "arrow.uturn.backward"),
        ("repost", "arrow.2.squarepath"),
        ("quote", "quote.bubble"),
        ("delete", "trash"),
        ("unpin", "pin.slash"),
        ("pin", "pin"),
        ("highlight", "sparkles"),
        ("change who can reply", "bubble.left"),
        ("edit", "pencil"),
        ("bookmark", "bookmark"),
        ("copy link", "link"),
        ("send via", "bubble"),
        ("share post via", "square.and.arrow.up"),
        ("share via", "square.and.arrow.up"),
        ("post photo", "photo"),
    ]

    public static func symbol(testID: String?, title: String) -> String? {
        if let testID, let symbol = byTestID[testID] {
            return symbol
        }
        let lowered = title.lowercased()
        return byTitlePrefix.first { lowered.hasPrefix($0.0) }?.1
    }
}
