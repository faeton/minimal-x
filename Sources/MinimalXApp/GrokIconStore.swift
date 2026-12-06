import AppKit
import MinimalXCore

/// The Grok icon X serves in its own sidebar, read once from a signed-in page and kept on this Mac
/// (`UserDefaults`), so the Grok tab shows it from the next launch on. The first good icon stays: X
/// draws other variants in other states, and the tab must not switch between them. Until X has
/// supplied it, the tab shows a system symbol.
@MainActor
final class GrokIconStore {
    static let shared = GrokIconStore()
    static let didChange = Notification.Name("local.minimalx.grokIconDidChange")
    /// Height in points; the width follows the icon's own proportions.
    static let height: CGFloat = 15

    /// `.v2`: icons kept by the first build could be X's selected variant; they are dropped once.
    private static let key = "grokNavIcon.v2"
    private static let retiredKeys = ["grokNavIcon"]
    private let defaults: UserDefaults
    private var icon: XNavIcon?
    private(set) var image: NSImage?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for retired in Self.retiredKeys { defaults.removeObject(forKey: retired) }
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(XNavIcon.self, from: data) {
            apply(saved)
        }
    }

    /// Keeps the first good icon; later ones never replace it.
    func update(_ next: XNavIcon) {
        guard icon == nil, apply(next) else { return }
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: Self.key)
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    @discardableResult
    private func apply(_ next: XNavIcon) -> Bool {
        guard let drawn = NSImage(data: next.svgData), drawn.size.width > 0, drawn.size.height > 0 else {
            return false
        }
        drawn.size = NSSize(width: (Self.height * CGFloat(next.aspectRatio)).rounded(), height: Self.height)
        drawn.isTemplate = true
        drawn.accessibilityDescription = "Grok"
        icon = next
        image = drawn
        return true
    }
}
