import CoreGraphics

/// Geometry for a window that shows several fixed-width X columns side by side.
///
/// Columns are always `columnWidth` wide. A window shows as many columns as fit on its screen,
/// so it is `visible × columnWidth` wide; extra columns (up to `maxColumnsPerWindow`) scroll
/// sideways. Adding a column grows the window toward the side the column was added on; removing
/// one keeps the remaining columns where they were on screen. Frames use AppKit screen coordinates.
public enum MinimalXColumnLayout {
    public static let columnWidth: CGFloat = 500
    /// Most columns one window can hold.
    public static let maxColumnsPerWindow = 5

    /// Most columns that fit side by side in the given visible screen width (at least one).
    public static func columnsFitting(visibleWidth: CGFloat) -> Int {
        max(1, Int((visibleWidth / columnWidth).rounded(.down)))
    }

    /// Columns shown at once: all of them when they fit, otherwise as many as fit.
    public static func visibleColumns(count: Int, fitting: Int) -> Int {
        max(1, min(count, fitting))
    }

    /// Nearest scroll offset that starts exactly at a column edge, kept inside the scrollable range.
    public static func snappedOffset(_ offset: CGFloat, count: Int, visible: Int) -> CGFloat {
        let maxIndex = max(0, count - visible)
        let index = min(maxIndex, max(0, Int((offset / columnWidth).rounded())))
        return CGFloat(index) * columnWidth
    }

    /// Scroll offset that shows the column at `index` completely, moving as little as possible.
    public static func revealOffset(index: Int, currentOffset: CGFloat, count: Int, visible: Int) -> CGFloat {
        let start = snappedOffset(currentOffset, count: count, visible: visible)
        let firstShown = Int((start / columnWidth).rounded())
        if index < firstShown {
            return snappedOffset(CGFloat(index) * columnWidth, count: count, visible: visible)
        }
        if index >= firstShown + visible {
            return snappedOffset(CGFloat(index - visible + 1) * columnWidth, count: count, visible: visible)
        }
        return start
    }

    /// The column whose toolbar sits under the window's close/minimize/zoom buttons at this offset.
    public static func leadingColumnIndex(offset: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count - 1, max(0, Int((offset / columnWidth).rounded())))
    }

    public static func windowWidth(columns: Int) -> CGFloat {
        CGFloat(max(1, columns)) * columnWidth
    }

    /// Index for a copy of the column at `source`: directly right of it, or directly left when `left`.
    public static func insertionIndex(copying source: Int, left: Bool) -> Int {
        left ? source : source + 1
    }

    /// With the window full, the column a link replaces: the last one, or the one before it when the
    /// link came from the last column (so the page clicked on stays). Nil when nothing can be replaced.
    public static func columnToReplace(openingFrom source: Int, count: Int) -> Int? {
        guard count > 1, (0..<count).contains(source) else { return nil }
        return source == count - 1 ? count - 2 : count - 1
    }

    /// Window frame after adding one column. Grows right, or left when `left`, then slides back
    /// inside `visible` when the wider window would cross a screen edge.
    public static func frameAfterInsert(_ frame: CGRect, left: Bool, visible: CGRect) -> CGRect {
        var next = frame
        next.size.width = frame.width + columnWidth
        if left {
            next.origin.x -= columnWidth
        }
        return clampHorizontally(next, into: visible)
    }

    /// Window frame after removing the column at `index` from `count` columns. Columns left of the
    /// removed one stay put; when the first column closes, the window's left edge moves right so
    /// the remaining columns do not jump.
    public static func frameAfterRemoving(_ frame: CGRect, index: Int, count: Int) -> CGRect {
        guard count > 1 else { return frame }
        var next = frame
        next.size.width = windowWidth(columns: count - 1)
        if index == 0 {
            next.origin.x += columnWidth
        }
        return next
    }

    /// Column that takes focus after the column at `closedIndex` closes, among `remaining` columns.
    public static func focusAfterClosing(_ closedIndex: Int, remaining: Int) -> Int {
        guard remaining > 0 else { return 0 }
        return min(max(0, closedIndex - 1), remaining - 1)
    }

    /// Column index under a point measured from the window content's left edge.
    public static func columnIndex(atX x: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count - 1, max(0, Int((x / columnWidth).rounded(.down))))
    }

    private static func clampHorizontally(_ frame: CGRect, into visible: CGRect) -> CGRect {
        guard !visible.isEmpty else { return frame }
        var next = frame
        if next.maxX > visible.maxX {
            next.origin.x = visible.maxX - next.width
        }
        if next.minX < visible.minX {
            next.origin.x = visible.minX
        }
        return next
    }
}
