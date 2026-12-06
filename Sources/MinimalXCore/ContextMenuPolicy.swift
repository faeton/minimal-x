import Foundation

/// One row of WebKit's right-click menu: an item (with WebKit's identifier, nil when it has none) or a
/// separator.
public enum XContextMenuEntry: Equatable, Sendable {
    case item(String?)
    case separator
}

/// One row of the cleaned-up menu.
public enum XContextMenuRow: Equatable, Sendable {
    /// WebKit's item at this index of the original menu, kept as it is.
    case webKit(Int)
    /// The app's Open Link item, in place of WebKit's Open Link items.
    case openLink
    /// The app's Save Image to Downloads item, in place of WebKit's Download Image.
    case saveImage
    case separator
}

/// Turns WebKit's browser-style right-click menu into a menu for what is under the pointer: browser
/// items (Reload, Back, Open in New Window, Download…) go, two of them make way for the app's own
/// items, and everything else (text, spelling, Look Up, Translate, video items, items WebKit adds
/// later) stays in place. Sharing lives in the post's Share menu and the column's ••• menu, so
/// WebKit's Share submenu goes too.
public enum XContextMenuPolicy {
    /// WebKit names its items with these identifiers (`_WKMenuItemIdentifier…` in WebKit).
    static let openLinkItems: Set<String> = [
        "WKMenuItemIdentifierOpenLink",
        "WKMenuItemIdentifierOpenLinkInNewWindow",
    ]
    static let downloadImageItem = "WKMenuItemIdentifierDownloadImage"
    static let shareItem = "WKMenuItemIdentifierShareMenu"
    static let inspectItem = "WKMenuItemIdentifierInspectElement"
    static let browserItems: Set<String> = [
        "WKMenuItemIdentifierReload",
        "WKMenuItemIdentifierGoBack",
        "WKMenuItemIdentifierGoForward",
        "WKMenuItemIdentifierDownloadLinkedFile",
        "WKMenuItemIdentifierOpenImageInNewWindow",
        "WKMenuItemIdentifierOpenFrameInNewWindow",
        "WKMenuItemIdentifierOpenMediaInNewWindow",
        "WKMenuItemIdentifierDownloadMedia",
    ]

    /// - Parameters:
    ///   - canOpenLink: the app knows the link under the click, so its Open Link item can replace WebKit's.
    ///   - canSaveImage: the click was on an X photo, so Save Image to Downloads can replace WebKit's.
    ///   - showsInspector: Web Inspector is on, so Inspect Element stays.
    public static func rows(
        for entries: [XContextMenuEntry],
        canOpenLink: Bool,
        canSaveImage: Bool,
        showsInspector: Bool
    ) -> [XContextMenuRow] {
        var rows: [XContextMenuRow] = []
        var addedOpenLink = false
        for (index, entry) in entries.enumerated() {
            guard case .item(let identifier) = entry else {
                rows.append(.separator)
                continue
            }
            guard let identifier else {
                rows.append(.webKit(index))
                continue
            }
            if openLinkItems.contains(identifier) {
                if canOpenLink, !addedOpenLink {
                    rows.append(.openLink)
                    addedOpenLink = true
                }
            } else if identifier == downloadImageItem {
                if canSaveImage { rows.append(.saveImage) }
            } else if browserItems.contains(identifier) || identifier == shareItem {
                continue
            } else if identifier == inspectItem {
                if showsInspector { rows.append(.webKit(index)) }
            } else {
                rows.append(.webKit(index))
            }
        }
        return tidySeparators(rows)
    }

    /// No separator at the start or end, and never two in a row.
    static func tidySeparators(_ rows: [XContextMenuRow]) -> [XContextMenuRow] {
        var tidy: [XContextMenuRow] = []
        for row in rows {
            if row == .separator, tidy.last == nil || tidy.last == .separator { continue }
            tidy.append(row)
        }
        if tidy.last == .separator { tidy.removeLast() }
        return tidy
    }
}
