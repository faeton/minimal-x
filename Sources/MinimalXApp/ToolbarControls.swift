import AppKit
import MinimalXCore

/// Shared look for the column toolbar: soft rounded fills that follow light and dark appearance.
/// Fills are resolved per appearance at draw time (a system color with alpha applied can freeze
/// to the appearance it was first used in, which made them vanish in light mode).
@MainActor
enum ToolbarStyle {
    static let hoverFill = tint(dark: 0.08, light: 0.055)
    static let pressedFill = tint(dark: 0.16, light: 0.10)
    static let trackFill = tint(dark: 0.05, light: 0.035)
    static let trackBorder = tint(dark: 0.10, light: 0.09)
    static let selectedFill = tint(dark: 0.14, light: 0.085)
    static let destructiveFill = NSColor.systemRed.withAlphaComponent(0.16)
    /// X's own blue, so the unread badge looks like the one X shows.
    static let badgeFill = NSColor(srgbRed: 0.114, green: 0.608, blue: 0.941, alpha: 1)
    static let buttonCornerRadius: CGFloat = 6

    /// White over dark backgrounds, black over light ones, at the given opacity.
    private static func tint(dark: CGFloat, light: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 1, alpha: dark)
                : NSColor(white: 0, alpha: light)
        }
    }
}

/// A borderless toolbar icon that shows a soft rounded fill while hovered or pressed.
/// A destructive button (close) turns red on hover so a stray click is less likely.
final class BarIconButton: NSButton {
    var isDestructive = false
    var restingTint: NSColor = .secondaryLabelColor {
        didSet { applyTint() }
    }

    private var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            applyTint()
            needsDisplay = true
        }
    }
    private var hoverArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled { isHovered = false }
            applyTint()
        }
    }

    override var isHidden: Bool {
        didSet {
            if isHidden { isHovered = false }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        isHovered = false
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = isEnabled
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func draw(_ dirtyRect: NSRect) {
        if isEnabled, isHovered || (cell?.isHighlighted ?? false) {
            let fill: NSColor
            if isDestructive {
                fill = ToolbarStyle.destructiveFill
            } else {
                fill = (cell?.isHighlighted ?? false) ? ToolbarStyle.pressedFill : ToolbarStyle.hoverFill
            }
            fill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: ToolbarStyle.buttonCornerRadius, yRadius: ToolbarStyle.buttonCornerRadius).fill()
        }
        super.draw(dirtyRect)
    }

    private func applyTint() {
        if isDestructive && isHovered {
            contentTintColor = .systemRed
        } else if isHovered {
            contentTintColor = .labelColor
        } else {
            contentTintColor = isEnabled ? restingTint : .tertiaryLabelColor
        }
    }
}

/// Home, Notifications, and Search in one rounded switcher that behaves like a native segmented control.
///
/// The control keeps one width (room for the longest label), so changing page never moves it. The
/// current page's segment is wide and labelled with a highlight behind it; on any other page (a post,
/// a profile) the three segments share the width and show icons only. On a change the highlight
/// slides to the new segment while the segments resize and the labels cross-fade, all on one
/// ease-out curve. The column chooses the tab synchronously on a click, so the highlight moves at once.
final class PageSwitcherView: NSView {
    var onSelect: ((XPageSection) -> Void)?

    private static let inset: CGFloat = 2
    private static let gap: CGFloat = 2
    private static let height: CGFloat = 28
    private static let animationDuration: TimeInterval = 0.32

    private let highlight = SwitcherHighlightView()
    private let segments: [SwitcherSegment]
    private var current: XPageSection?
    private var hasAppliedState = false
    private var lastLaidOutSize: NSSize = .zero
    /// Segment the highlight last sat behind, so it can shrink away with that segment.
    private var lastHighlightedIndex: Int?

    override init(frame frameRect: NSRect) {
        segments = XPageSection.allCases.map { SwitcherSegment(section: $0) }
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Page")

        highlight.alphaValue = 0
        addSubview(highlight)
        for segment in segments {
            let section = segment.section
            segment.onPress = { [weak self] in self?.onSelect?(section) }
            addSubview(segment)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var wantsUpdateLayer: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.totalWidth, height: Self.height)
    }

    /// Wide enough for the longest label beside the other, icon-only segments.
    private static var totalWidth: CGFloat {
        let widest = XPageSection.allCases.map(SwitcherSegment.expandedWidth(for:)).max() ?? 0
        let others = CGFloat(XPageSection.allCases.count - 1)
        return inset * 2 + gap * others + SwitcherSegment.compactWidth * others + widest
    }

    /// Marks the tab on screen and X's unread count.
    func update(current next: XPageSection?, unreadBadge: String?) {
        let notifications = segment(for: .notifications)
        let badgeChanged = notifications.badgeText != unreadBadge
        notifications.badgeText = unreadBadge

        if next != current || !hasAppliedState {
            let animate = hasAppliedState
            current = next
            hasAppliedState = true
            relayout(animated: animate)
        } else if badgeChanged {
            relayout(animated: true)
        }
    }

    private func segment(for section: XPageSection) -> SwitcherSegment {
        segments.first { $0.section == section }!
    }

    override func layout() {
        super.layout()
        // The control's own size is fixed, so only a real size change re-lays it out here;
        // state changes lay out (and animate) through `relayout`.
        guard bounds.size != lastLaidOutSize else { return }
        lastLaidOutSize = bounds.size
        relayout(animated: false)
    }

    override func updateLayer() {
        guard let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = ToolbarStyle.trackFill.cgColor
            layer.borderColor = ToolbarStyle.trackBorder.cgColor
        }
        layer.borderWidth = 1
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func relayout(animated: Bool) {
        for segment in segments {
            segment.isCurrent = segment.section == current
        }
        let frames = segmentFrames()
        let currentIndex = segments.firstIndex { $0.section == current }
        let currentFrame = currentIndex.map { frames[$0] }
        // With no current page the highlight fades out while shrinking with the segment it was behind.
        let highlightFrame = currentFrame ?? lastHighlightedIndex.map { frames[$0] }
        let animate = animated && window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let currentIndex, highlight.alphaValue < 0.01 {
            // Appearing from "no page": grow out of the segment's present size instead of sliding in.
            highlight.frame = segments[currentIndex].frame
        }
        lastHighlightedIndex = currentIndex ?? lastHighlightedIndex

        guard animate else {
            for (segment, frame) in zip(segments, frames) {
                segment.frame = frame
                segment.layoutContent(animated: false)
            }
            if let highlightFrame { highlight.frame = highlightFrame }
            highlight.alphaValue = currentFrame == nil ? 0 : 1
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.animationDuration
            // Fast start, long gentle settle: the ease-out AppKit uses for sliding selection.
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            context.allowsImplicitAnimation = true
            for (segment, frame) in zip(segments, frames) {
                segment.animator().frame = frame
                segment.layoutContent(animated: true)
            }
            if let highlightFrame { highlight.animator().frame = highlightFrame }
            highlight.animator().alphaValue = currentFrame == nil ? 0 : 1
        }
    }

    /// Segment frames for the current state. The current segment takes whatever the others leave.
    private func segmentFrames() -> [NSRect] {
        let available = Self.totalWidth - Self.inset * 2 - Self.gap * 2
        var widths: [CGFloat]
        if let index = segments.firstIndex(where: { $0.section == current }) {
            widths = segments.map(\.compactWidthNeeded)
            widths[index] = 0
            widths[index] = available - widths.reduce(0, +)
        } else {
            let equal = (available / 3).rounded(.down)
            widths = [equal, available - equal * 2, equal]
        }
        var x = Self.inset
        return widths.map { width in
            defer { x += width + Self.gap }
            return NSRect(x: x, y: Self.inset, width: width, height: Self.height - Self.inset * 2)
        }
    }
}

/// The filled pill behind the current segment. Drawn by its layer so it resizes cleanly mid-animation.
private final class SwitcherHighlightView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        guard let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = ToolbarStyle.selectedFill.cgColor
        }
        layer.cornerRadius = ToolbarStyle.buttonCornerRadius
        layer.cornerCurve = .continuous
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// One switcher segment: an icon, plus its name while it is the current page. Its parent sets its
/// frame; it places its own icon, label, and badge.
private final class SwitcherSegment: NSView {
    static let compactWidth: CGFloat = 32
    private static let sidePadding: CGFloat = 8
    private static let iconSize: CGFloat = 18
    private static let labelSpacing: CGFloat = 4
    private static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    /// Badge starts this far right of the icon's center, so it grows away from the icon.
    private static let badgeOffset: CGFloat = 3

    let section: XPageSection
    var onPress: (() -> Void)?

    var isCurrent = false {
        didSet {
            guard isCurrent != oldValue else { return }
            applyColors()
            updateAccessibility()
        }
    }

    var badgeText: String? {
        didSet {
            guard badgeText != oldValue else { return }
            if let badgeText { badge.text = badgeText }
            updateAccessibility()
        }
    }

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let badge = BadgeView()
    private var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            applyColors()
            needsDisplay = true
        }
    }
    private var isPressed = false {
        didSet {
            guard isPressed != oldValue else { return }
            needsDisplay = true
        }
    }
    private var hoverArea: NSTrackingArea?

    /// Width of this section's segment while it is current: padding, icon, gap, label, padding.
    static func expandedWidth(for section: XPageSection) -> CGFloat {
        let label = ceil(title(for: section).size(withAttributes: [.font: titleFont]).width)
        return sidePadding * 2 + iconSize + labelSpacing + label
    }

    /// Width this segment needs while not current: an icon, or an icon plus its unread badge.
    var compactWidthNeeded: CGFloat {
        guard showsBadge else { return Self.compactWidth }
        // The icon stays centered, so the badge needs room on both halves.
        let rightHalf = Self.badgeOffset + badge.intrinsicContentSize.width + 3
        return max(Self.compactWidth, (rightHalf * 2).rounded(.up))
    }

    private var showsBadge: Bool { badgeText != nil && !isCurrent }

    init(section: XPageSection) {
        self.section = section
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true

        iconView.image = Self.icon(for: section)
        iconView.imageScaling = .scaleNone
        if section == .grok {
            NotificationCenter.default.addObserver(
                self, selector: #selector(grokIconDidChange(_:)), name: GrokIconStore.didChange, object: nil
            )
        }
        iconView.frame = NSRect(x: 0, y: 0, width: Self.iconSize, height: Self.iconSize)

        titleField.stringValue = Self.title(for: section)
        titleField.font = Self.titleFont
        titleField.lineBreakMode = .byClipping
        titleField.alphaValue = 0
        titleField.sizeToFit()

        badge.alphaValue = 0

        addSubview(iconView)
        addSubview(titleField)
        addSubview(badge)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        applyColors()
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var wantsUpdateLayer: Bool { true }

    /// Places the icon, label, and badge for the segment's current frame and state. The icon and
    /// label are centered as a group; the label fades in beside the icon only while current.
    func layoutContent(animated: Bool) {
        let size = frame.size
        let titleSize = titleField.frame.size
        let groupWidth = isCurrent ? Self.iconSize + Self.labelSpacing + titleSize.width : Self.iconSize
        let iconX = ((size.width - groupWidth) / 2).rounded()
        let iconFrame = NSRect(x: iconX, y: ((size.height - Self.iconSize) / 2).rounded(), width: Self.iconSize, height: Self.iconSize)
        let titleFrame = NSRect(
            x: iconFrame.maxX + Self.labelSpacing,
            y: ((size.height - titleSize.height) / 2).rounded(),
            width: titleSize.width,
            height: titleSize.height
        )
        let badgeSize = badge.intrinsicContentSize
        let badgeFrame = NSRect(x: (iconFrame.midX + Self.badgeOffset).rounded(), y: 0, width: badgeSize.width, height: badgeSize.height)
        let titleAlpha: CGFloat = isCurrent ? 1 : 0
        let badgeAlpha: CGFloat = showsBadge ? 1 : 0

        guard animated else {
            iconView.frame = iconFrame
            titleField.frame = titleFrame
            titleField.alphaValue = titleAlpha
            badge.frame = badgeFrame
            badge.alphaValue = badgeAlpha
            return
        }
        iconView.animator().frame = iconFrame
        titleField.animator().frame = titleFrame
        badge.animator().frame = badgeFrame
        badge.animator().alphaValue = badgeAlpha
        if isCurrent {
            titleField.animator().alphaValue = titleAlpha
        } else {
            // The outgoing label clears quickly so it never overlaps the incoming one.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                titleField.animator().alphaValue = titleAlpha
            }
        }
    }

    /// Clicks anywhere on the segment, including its icon and label, belong to the segment.
    override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` is in the superview's coordinates, the same space as `frame`.
        guard !isHidden else { return nil }
        return frame.contains(point) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        isHovered = false
        isPressed = false
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside { onPress?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    /// Hover and press fills live on the layer so they resize cleanly while the segment animates.
    /// The current page's fill is the parent's sliding highlight, not drawn here.
    override func updateLayer() {
        guard let layer else { return }
        let fill: NSColor?
        if isPressed {
            fill = ToolbarStyle.pressedFill
        } else if isHovered && !isCurrent {
            fill = ToolbarStyle.hoverFill
        } else {
            fill = nil
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = fill?.cgColor
        }
        layer.cornerRadius = ToolbarStyle.buttonCornerRadius
        layer.cornerCurve = .continuous
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func applyColors() {
        let strong = isCurrent || isHovered
        iconView.contentTintColor = strong ? .labelColor : .secondaryLabelColor
        titleField.textColor = .labelColor
        needsDisplay = true
    }

    private func updateAccessibility() {
        var label = Self.title(for: section)
        if let badgeText { label += ", \(badgeText) unread" }
        if isCurrent { label += ", current page" }
        setAccessibilityLabel(label)
        var tip = Self.tooltip(for: section)
        if let badgeText { tip += " — \(badgeText) unread" }
        toolTip = tip
    }

    /// X's own Grok icon once a signed-in page has supplied it; system symbols otherwise.
    private static func icon(for section: XPageSection) -> NSImage? {
        if section == .grok, let grok = GrokIconStore.shared.image {
            return grok
        }
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        return NSImage(systemSymbolName: symbol(for: section), accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    @objc private func grokIconDidChange(_ note: Notification) {
        iconView.image = Self.icon(for: section)
    }

    private static func symbol(for section: XPageSection) -> String {
        switch section {
        case .home: return "house"
        case .grok: return "sparkle"
        case .notifications: return "bell"
        case .search: return "magnifyingglass"
        }
    }

    private static func title(for section: XPageSection) -> String {
        switch section {
        case .home: return "Home"
        case .grok: return "Grok"
        case .notifications: return "Alerts"
        case .search: return "Search"
        }
    }

    private static func tooltip(for section: XPageSection) -> String {
        switch section {
        case .home: return "Home / Scroll to Top / Refresh (⌘⇧H)"
        case .grok: return "Grok / New Chat (⌘⇧G)"
        case .notifications: return "Alerts (⌘⇧N)"
        case .search: return "Search (⌘⇧F)"
        }
    }
}

/// A small blue capsule with white digits, like X's own unread badge.
private final class BadgeView: NSView {
    var text: String? {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private static let font = NSFont.systemFont(ofSize: 9, weight: .bold)
    private static let height: CGFloat = 14

    override var intrinsicContentSize: NSSize {
        let textWidth = (text ?? "").size(withAttributes: [.font: Self.font]).width
        return NSSize(width: max(Self.height, ceil(textWidth) + 8), height: Self.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let text else { return }
        ToolbarStyle.badgeFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        text.draw(at: origin, withAttributes: attributes)
    }
}
