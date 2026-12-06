import CoreGraphics
import Testing
@testable import MinimalXCore

@Suite("Page switcher layout")
struct SwitcherLayoutTests {
    // The app's switcher: 186pt wide, 2pt insets and gaps, 32pt icon segments, Alerts 40pt with its badge.
    let inner: CGFloat = 186 - 2 * 2
    let gap: CGFloat = 2

    private func filled(_ widths: [CGFloat]) -> CGFloat {
        widths.reduce(0, +) + gap * CGFloat(widths.count - 1)
    }

    @Test("Segments and gaps fill the inside exactly, whichever of the four tabs is current")
    func eachTabCurrent() {
        for current in 0..<4 {
            for badged in [false, true] {
                var compact: [CGFloat] = [32, 32, 32, 32]
                if badged, current != 2 { compact[2] = 40 }
                let widths = XSwitcherLayout.segmentWidths(compactWidths: compact, current: current, innerWidth: inner, gap: gap)
                #expect(widths.count == 4)
                #expect(filled(widths) == inner, "current \(current), badge \(badged)")
                for index in widths.indices where index != current {
                    #expect(widths[index] == compact[index])
                }
            }
        }
    }

    @Test("Home current with the Alerts badge: Home gets 72pt, the others keep their sizes")
    func homeWithBadge() {
        let widths = XSwitcherLayout.segmentWidths(compactWidths: [32, 32, 40, 32], current: 0, innerWidth: inner, gap: gap)
        #expect(widths == [72, 32, 40, 32])
    }

    @Test("With no current page the four segments share the inside")
    func noCurrentPage() {
        let widths = XSwitcherLayout.segmentWidths(compactWidths: [32, 32, 40, 32], current: nil, innerWidth: inner, gap: gap)
        #expect(widths.count == 4)
        #expect(filled(widths) == inner)
        #expect(Set(widths.dropLast()).count == 1)
    }

    @Test("Nothing to lay out gives no widths")
    func empty() {
        #expect(XSwitcherLayout.segmentWidths(compactWidths: [], current: nil, innerWidth: inner, gap: gap).isEmpty)
    }
}
