import CoreGraphics

/// Segment widths for the column's page switcher (Home, Grok, Alerts, Search).
public enum XSwitcherLayout {
    /// Widths of the segments inside a switcher whose inside (its width minus both insets) is
    /// `innerWidth`, with `gap` between neighbours, so segments and gaps always fill it exactly.
    ///
    /// - Parameters:
    ///   - compactWidths: each segment's width while it is not the current page (an icon, or an icon
    ///     and its unread badge).
    ///   - current: the current page's segment, which takes whatever the others leave; with none,
    ///     the segments share the width evenly (any rounding remainder goes to the last).
    public static func segmentWidths(
        compactWidths: [CGFloat],
        current: Int?,
        innerWidth: CGFloat,
        gap: CGFloat
    ) -> [CGFloat] {
        let count = compactWidths.count
        guard count > 0 else { return [] }
        let available = innerWidth - gap * CGFloat(count - 1)
        if let current, compactWidths.indices.contains(current) {
            var widths = compactWidths
            widths[current] = 0
            widths[current] = available - widths.reduce(0, +)
            return widths
        }
        let equal = (available / CGFloat(count)).rounded(.down)
        var widths = Array(repeating: equal, count: count)
        widths[count - 1] = available - equal * CGFloat(count - 1)
        return widths
    }
}
