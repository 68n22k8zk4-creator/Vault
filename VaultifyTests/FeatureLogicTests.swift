import XCTest
@testable import Vaultify

final class FeatureLogicTests: XCTestCase {
    func testDataURLDecoding() throws {
        let gif = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])
        let decoded = try XCTUnwrap(ImageLongPress.decodeDataURL("data:image/gif;base64," + gif.base64EncodedString()))
        XCTAssertEqual(decoded.data, gif)
        XCTAssertEqual(decoded.ext, "gif")
        XCTAssertEqual(ImageLongPress.decodeDataURL("data:image/png;base64,AAAA")?.ext, "png")
        XCTAssertNil(ImageLongPress.decodeDataURL("data:text/plain,hello"))
        XCTAssertNil(ImageLongPress.decodeDataURL("https://example.com/a.jpg"))
    }

    func testPressedMediaRules() {
        let web = PressedMedia(source: "https://example.com/cat.gif", kind: .gif, link: nil, width: 1, height: 1)
        XCTAssertTrue(web.isSavable)
        XCTAssertEqual(web.suggestedName, "cat.gif")
        let noExtension = PressedMedia(source: "https://example.com/images?q=1", kind: .image, link: nil, width: 1, height: 1)
        XCTAssertNil(noExtension.suggestedName)
        let blobVideo = PressedMedia(source: "blob:https://example.com/123", kind: .video, link: nil, width: 1, height: 1)
        XCTAssertFalse(blobVideo.isSavable, "MediaSource / DRM video must not be saved")
        let stream = PressedMedia(source: "https://example.com/live.m3u8", kind: .video, link: nil, width: 1, height: 1)
        XCTAssertFalse(stream.isSavable)
    }

    func testDuplicatePairKeyIsOrderIndependent() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(DuplicateScanner.pairKey(a, b), DuplicateScanner.pairKey(b, a))
        XCTAssertNotEqual(DuplicateScanner.pairKey(a, b), DuplicateScanner.pairKey(a, UUID()))
    }
}
