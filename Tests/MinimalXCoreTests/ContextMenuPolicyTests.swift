import Testing
@testable import MinimalXCore

@Suite("Right-click menu")
struct ContextMenuPolicyTests {
    private func item(_ name: String) -> XContextMenuEntry { .item("WKMenuItemIdentifier" + name) }

    @Test("A link's menu offers the app's Open Link and drops browser items")
    func linkMenu() {
        let entries: [XContextMenuEntry] = [
            item("OpenLink"), item("OpenLinkInNewWindow"), item("DownloadLinkedFile"), item("CopyLink"),
            .separator, item("ShareMenu"),
            .separator, item("InspectElement"),
        ]
        let rows = XContextMenuPolicy.rows(for: entries, canOpenLink: true, canSaveImage: false, showsInspector: false)
        #expect(rows == [.openLink, .webKit(3)])
    }

    @Test("A photo's menu keeps Copy Image and saves to Downloads instead of opening a window")
    func photoMenu() {
        let entries: [XContextMenuEntry] = [
            item("OpenLink"), item("OpenLinkInNewWindow"), item("DownloadLinkedFile"), item("CopyLink"),
            .separator,
            item("OpenImageInNewWindow"), item("DownloadImage"), item("CopyImage"),
        ]
        let rows = XContextMenuPolicy.rows(for: entries, canOpenLink: true, canSaveImage: true, showsInspector: false)
        #expect(rows == [.openLink, .webKit(3), .separator, .saveImage, .webKit(7)])
    }

    @Test("A page's menu loses Back, Forward and Reload, leaving no stray separators")
    func pageMenu() {
        let entries: [XContextMenuEntry] = [item("GoBack"), item("GoForward"), item("Reload"), .separator, item("InspectElement")]
        #expect(XContextMenuPolicy.rows(for: entries, canOpenLink: false, canSaveImage: false, showsInspector: false).isEmpty)
        #expect(XContextMenuPolicy.rows(for: entries, canOpenLink: false, canSaveImage: false, showsInspector: true) == [.webKit(4)])
    }

    @Test("Text, video and unknown items stay where WebKit put them")
    func keepsEverythingElse() {
        let entries: [XContextMenuEntry] = [
            item("Copy"), item("LookUp"), item("Translate"), .separator,
            item("SpeechMenu"), .item(nil), .item("SomethingNew"), .separator,
            item("TogglePictureInPicture"), item("ToggleFullScreen"), item("CopyMediaLink"),
            item("OpenMediaInNewWindow"), item("DownloadMedia"),
        ]
        let rows = XContextMenuPolicy.rows(for: entries, canOpenLink: false, canSaveImage: false, showsInspector: false)
        #expect(rows == [.webKit(0), .webKit(1), .webKit(2), .separator, .webKit(4), .webKit(5), .webKit(6), .separator, .webKit(8), .webKit(9), .webKit(10)])
    }

    @Test("Copy Link stays when the app has nothing to put in place of Open Link; Share never shows")
    func fallsBackWhenAppKnowsNothing() {
        let entries: [XContextMenuEntry] = [item("OpenLink"), item("CopyLink"), .separator, item("ShareMenu")]
        // No link known: WebKit's Open Link goes (it would navigate this column); sharing lives in the
        // post's Share menu and the ••• menu.
        let rows = XContextMenuPolicy.rows(for: entries, canOpenLink: false, canSaveImage: false, showsInspector: false)
        #expect(rows == [.webKit(1)])
    }
}
