import AppKit
import Testing
@testable import MinimalXCore

@Suite("Sidebar icons read from X")
struct NavIconTests {
    // A made-up shape (a square with a square hole); the real icon is only ever read from X's page.
    private let square = "M2 2h20v20H2z M8 8v8h8V8z"

    @Test("A single-path icon is kept and drawn as a template-ready SVG")
    func parsesAndDraws() throws {
        let icon = try #require(XNavIcon.parse(["viewBox": "0 0 24 24", "d": square, "fillRule": "evenodd"]))
        #expect(icon.viewBox == "0 0 24 24")
        #expect(icon.evenOdd)
        #expect(icon.aspectRatio == 1)
        let image = try #require(NSImage(data: icon.svgData))
        #expect(image.size == NSSize(width: 24, height: 24))
        #expect(XNavIcon.parse(["viewBox": "0,0,33,32", "d": square])?.aspectRatio == 33.0 / 32.0)
    }

    @Test("Anything that is not a plain path of sensible size is ignored")
    func refusesOddInput() {
        #expect(XNavIcon.parse(["viewBox": "0 0 24 24", "d": "M2 2\"/><script>"]) == nil)
        #expect(XNavIcon.parse(["viewBox": "0 0 24 24", "d": "L2 2h20"]) == nil)
        #expect(XNavIcon.parse(["viewBox": "0 0 24 24", "d": "M" + String(repeating: "1 ", count: 2100)]) == nil)
        #expect(XNavIcon.parse(["viewBox": "0 0 0 24", "d": square]) == nil)
        #expect(XNavIcon.parse(["viewBox": "0 0 24", "d": square]) == nil)
        #expect(XNavIcon.parse(["viewBox": "0 0 5000 24", "d": square]) == nil)
        #expect(XNavIcon.parse(["d": square]) == nil)
    }
}
