import CoreGraphics
import Foundation
import Testing
@testable import MinimalXCore

@Suite("Native post menus")
struct NativeMenuTests {
    private func body(items: [[String: Any]], anchorX: Double = 640) -> [String: Any] {
        [
            "id": "doc-1",
            "items": items,
            "anchor": ["x": anchorX, "y": 67, "width": 19, "height": 20],
            "viewportWidth": 760,
        ]
    }

    @Test("Reads X's menu: titles, ids, disabled items and the button under which it opens")
    func parses() throws {
        let request = try #require(XNativeMenuRequest.parse(body(items: [
            ["title": "Not interested in this post", "testid": "", "disabled": false],
            ["title": " Block @alice ", "testid": "block", "disabled": true],
        ])))
        #expect(request.id == "doc-1")
        #expect(request.items == [
            XNativeMenuItem(title: "Not interested in this post"),
            XNativeMenuItem(title: "Block @alice", testID: "block", isEnabled: false),
        ])
        #expect(request.anchor == CGRect(x: 640, y: 67, width: 19, height: 20))
        #expect(request.alignsRight)
        #expect(XNativeMenuRequest.parse(body(items: [["title": "Repost"]], anchorX: 262))?.alignsRight == false)
        #expect(request.isShareMenu == false)
        #expect(request.postURL == nil)

        var share = body(items: [["title": "Copy link"]])
        share["menu"] = "share"
        share["post"] = "https://x.com/alice/status/101"
        let shareRequest = try #require(XNativeMenuRequest.parse(share))
        #expect(shareRequest.isShareMenu)
        #expect(shareRequest.postURL?.absoluteString == "https://x.com/alice/status/101")
        // Only a post link is kept; anything else is dropped (the menu still shows).
        share["post"] = "https://example.com/alice/status/101"
        #expect(try #require(XNativeMenuRequest.parse(share)).postURL == nil)
    }

    @Test("Anything malformed is refused, so X's own menu shows")
    func refusesMalformed() {
        #expect(XNativeMenuRequest.parse(body(items: [])) == nil)
        #expect(XNativeMenuRequest.parse(body(items: [["title": "  "]])) == nil)
        #expect(XNativeMenuRequest.parse(body(items: [["title": String(repeating: "x", count: 201)]])) == nil)
        #expect(XNativeMenuRequest.parse(body(items: Array(repeating: ["title": "A"], count: 41))) == nil)
        var noID = body(items: [["title": "A"]])
        noID["id"] = ""
        #expect(XNativeMenuRequest.parse(noID) == nil)
        var noAnchor = body(items: [["title": "A"]])
        noAnchor["anchor"] = ["x": 1]
        #expect(XNativeMenuRequest.parse(noAnchor) == nil)
    }

    @Test("Known items get Mac icons by X's id first, then by English title; others get none")
    func icons() {
        #expect(XNativeMenuIcons.symbol(testID: "report", title: "Signaler") == "flag")
        #expect(XNativeMenuIcons.symbol(testID: nil, title: "Unfollow @alice") == "person.badge.minus")
        #expect(XNativeMenuIcons.symbol(testID: nil, title: "Follow @alice") == "person.badge.plus")
        #expect(XNativeMenuIcons.symbol(testID: nil, title: "Mute this conversation") == "bell.slash")
        #expect(XNativeMenuIcons.symbol(testID: nil, title: "Mute @alice") == "speaker.slash")
        #expect(XNativeMenuIcons.symbol(testID: nil, title: "Something new") == nil)
    }

    @Test("Copy link puts the post's own link on the clipboard; nothing else does")
    func copyLink() throws {
        var share = body(items: [["title": "Copy link"], ["title": "Share post via …"], ["title": "Bookmark"]])
        share["menu"] = "share"
        share["post"] = "https://x.com/alice/status/101"
        let request = try #require(XNativeMenuRequest.parse(share))
        #expect(request.linkToCopy(forChoice: 0)?.absoluteString == "https://x.com/alice/status/101")
        #expect(request.linkToCopy(forChoice: 1) == nil)
        #expect(request.linkToCopy(forChoice: 2) == nil)
        #expect(request.linkToCopy(forChoice: nil) == nil)
        #expect(request.linkToCopy(forChoice: 9) == nil)
        // Without a known post link nothing is copied (X's own click still happens).
        share["post"] = nil
        #expect(try #require(XNativeMenuRequest.parse(share)).linkToCopy(forChoice: 0) == nil)
        #expect(XNativeMenuItem(title: "Copy link to post", testID: nil, isEnabled: true).isCopyLink)
        #expect(!XNativeMenuItem(title: "Copy text", testID: nil, isEnabled: true).isCopyLink)
    }
}
