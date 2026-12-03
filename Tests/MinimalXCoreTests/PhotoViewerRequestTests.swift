import CoreGraphics
import Foundation
import Testing
@testable import MinimalXCore

@Suite("PhotoViewerRequest and XMediaURL Validation")
struct PhotoViewerRequestTests {
    @Test("XMediaURL accepts only HTTPS pbs.twimg.com/media URLs and upgrades to 4096x4096")
    func mediaURLValidationAndSizing() throws {
        let modern = try #require(URL(string: "https://pbs.twimg.com/media/Abc_123-XYZ?format=jpg&name=small"))
        #expect(XMediaURL.isPhoto(modern))
        #expect(XMediaURL.fullSize(modern)?.absoluteString == "https://pbs.twimg.com/media/Abc_123-XYZ?format=jpg&name=4096x4096")
        #expect(XMediaURL.large(modern)?.absoluteString == "https://pbs.twimg.com/media/Abc_123-XYZ?format=jpg&name=large")
        #expect(XMediaURL.fileName(for: modern) == "Abc_123-XYZ.jpg")

        let legacy = try #require(URL(string: "https://pbs.twimg.com/media/OldPhoto123.png?name=medium"))
        #expect(XMediaURL.isPhoto(legacy))
        #expect(XMediaURL.fullSize(legacy)?.absoluteString == "https://pbs.twimg.com/media/OldPhoto123?format=png&name=4096x4096")
        #expect(XMediaURL.fileName(for: legacy) == "OldPhoto123.png")

        // Each size caches under its own name, so a small or large file is never taken for the original.
        #expect(XMediaURL.cacheFileName(for: modern) == "Abc_123-XYZ-small.jpg")
        #expect(XMediaURL.cacheFileName(for: XMediaURL.large(modern)!) == "Abc_123-XYZ-large.jpg")
        #expect(XMediaURL.cacheFileName(for: XMediaURL.fullSize(modern)!) == "Abc_123-XYZ-4096x4096.jpg")
        #expect(XMediaURL.cacheFileName(for: XMediaURL.fullSize(legacy)!) == "OldPhoto123-4096x4096.png")
        let noSize = try #require(URL(string: "https://pbs.twimg.com/media/Plain1?format=webp"))
        #expect(XMediaURL.cacheFileName(for: noSize) == "Plain1-orig.webp")
        let oddSize = try #require(URL(string: "https://pbs.twimg.com/media/Plain1?format=jpg&name=../x"))
        #expect(XMediaURL.cacheFileName(for: oddSize) == "Plain1-orig.jpg")

        let rejected = [
            "http://pbs.twimg.com/media/Abc123?format=jpg",
            "https://evil.example/media/Abc123?format=jpg",
            "https://pbs.twimg.com.evil.example/media/Abc123?format=jpg",
            "https://user@pbs.twimg.com/media/Abc123?format=jpg",
            "https://pbs.twimg.com:8443/media/Abc123?format=jpg",
            "https://pbs.twimg.com/profile_images/123/avatar.jpg",
            "https://pbs.twimg.com/media/bad/extra?format=jpg",
            "https://pbs.twimg.com/media/..%2Fsecret?format=jpg",
        ]
        for raw in rejected {
            let url = try #require(URL(string: raw))
            #expect(!XMediaURL.isPhoto(url), "Should reject \(raw)")
            #expect(XMediaURL.fullSize(url) == nil)
        }
    }

    @Test("XPhotoViewerRequest validates post URLs, photo count, media host, alt text, and index clamping")
    func requestParsingAndSafety() throws {
        #expect(XPhotoViewerRequest.isPostURL(URL(string: "https://x.com/jack/status/20")!))
        #expect(XPhotoViewerRequest.isPostURL(URL(string: "https://twitter.com/user_1/status/1234567890")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "https://x.com/jack/status/20/photo/1")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "http://x.com/jack/status/20")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "https://x.com.evil/jack/status/20")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "https://user@x.com/jack/status/20")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "https://x.com:8443/jack/status/20")!))
        #expect(!XPhotoViewerRequest.isPostURL(URL(string: "https://x.com/jack/status/notdigits")!))

        let validBody: [String: Any] = [
            "kind": "openPhotos",
            "post": "https://x.com/alice/status/101",
            "index": 99,
            "photos": [
                ["url": "https://pbs.twimg.com/media/One_1?format=jpg&name=small", "alt": "  Ocean sunset  ", "x": 10.0, "y": 20.0, "w": 300.0, "h": 200.0],
                ["url": "https://pbs.twimg.com/media/Two_2?format=png&name=small", "alt": "Image", "x": 10.0, "y": 230.0, "w": -5.0, "h": 180.0],
            ],
        ]
        let parsed = try #require(XPhotoViewerRequest.parse(validBody))
        #expect(parsed.postURL.absoluteString == "https://x.com/alice/status/101")
        #expect(parsed.startIndex == 1)
        #expect(parsed.photos.count == 2)
        #expect(parsed.photos[0].altText == "Ocean sunset")
        #expect(parsed.photos[0].fullURL.absoluteString == "https://pbs.twimg.com/media/One_1?format=jpg&name=4096x4096")
        #expect(parsed.photos[0].pageRect == CGRect(x: 10, y: 20, width: 300, height: 200))
        #expect(parsed.photos[1].altText == nil)
        #expect(parsed.photos[1].pageRect.width == 0)

        // X's carousel posts hold more than four photos (five seen live): all of them open.
        let fivePhotos = (1...5).map { i -> [String: Any] in
            ["url": "https://pbs.twimg.com/media/Pic_\(i)?format=jpg&name=small", "alt": "", "x": 0, "y": 0, "w": 10, "h": 10]
        }
        let carousel = try #require(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 4, "photos": fivePhotos]))
        #expect(carousel.photos.count == 5)
        #expect(carousel.startIndex == 4)

        // A sibling that fails the checks is left out and the start index follows the clicked photo;
        // a clicked photo that fails them rejects the request.
        var withBadSibling = fivePhotos
        withBadSibling[1]["url"] = "https://evil.example/media/Pic_2?format=jpg"
        let trimmed = try #require(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 3, "photos": withBadSibling]))
        #expect(trimmed.photos.count == 4)
        #expect(trimmed.startIndex == 2)
        #expect(trimmed.photos[2].previewURL.absoluteString.contains("Pic_4"))
        #expect(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 1, "photos": withBadSibling]) == nil)
        #expect(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 9, "photos": fivePhotos])?.startIndex == 4)

        // Reject more photos than any post can hold.
        let tooMany = (1...(XPhotoViewerRequest.maxPhotos + 1)).map { i -> [String: Any] in
            ["url": "https://pbs.twimg.com/media/Pic_\(i)?format=jpg&name=small", "alt": "", "x": 0, "y": 0, "w": 10, "h": 10]
        }
        #expect(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 0, "photos": tooMany]) == nil)

        // Reject empty photos or non-pbs.twimg.com photo or non-post URL.
        #expect(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://x.com/alice/status/101", "index": 0, "photos": []]) == nil)
        #expect(XPhotoViewerRequest.parse(["kind": "openPhotos", "post": "https://evil.example/alice/status/101", "index": 0, "photos": [fivePhotos[0]]]) == nil)
        #expect(XPhotoViewerRequest.parse([
            "kind": "openPhotos",
            "post": "https://x.com/alice/status/101",
            "index": 0,
            "photos": [["url": "https://evil.example/media/Pic_1?format=jpg", "alt": "", "x": 0, "y": 0, "w": 10, "h": 10]],
        ]) == nil)
    }

    @Test("The loading picture takes the photo's shape, bounded, at Quick Look's size")
    func placeholderSize() {
        #expect(XPhotoPlaceholder.size(for: CGRect(x: 0, y: 0, width: 400, height: 300)) == CGSize(width: 1200, height: 900))
        #expect(XPhotoPlaceholder.size(for: CGRect(x: 0, y: 0, width: 200, height: 400)) == CGSize(width: 600, height: 1200))
        #expect(XPhotoPlaceholder.size(for: CGRect(x: 0, y: 0, width: 1000, height: 10)) == CGSize(width: 1200, height: 400))
        #expect(XPhotoPlaceholder.size(for: CGRect(x: 0, y: 0, width: 10, height: 1000)) == CGSize(width: 400, height: 1200))
        #expect(XPhotoPlaceholder.size(for: .zero) == CGSize(width: 1200, height: 900))
    }
}
