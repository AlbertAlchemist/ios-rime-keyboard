@testable import HamsterKit
import XCTest

final class KeyboardFontsTest: XCTestCase {
  func testListsAndLookup() {
    XCTAssertTrue(KeyboardFonts.exists("journal"))
    XCTAssertFalse(KeyboardFonts.exists("family:没有这个字体"))
    XCTAssertTrue(KeyboardFonts.installed().contains { $0.id == "family:Georgia" })
    XCTAssertFalse(KeyboardFonts.needsDownload("family:Georgia"))
    XCTAssertFalse(KeyboardFonts.needsDownload("system"))
    XCTAssertEqual(KeyboardFonts.font(ofSize: 18, id: "family:Georgia").familyName, "Georgia")
    XCTAssertTrue(KeyboardFonts.font(ofSize: 18, weight: .bold, id: "family:Georgia").fontDescriptor.symbolicTraits.contains(.traitBold))
let names = KeyboardFonts.downloadable(chinese: true), english = KeyboardFonts.installed()
    print("英文：", english.map(\.title), "可下载英文：", KeyboardFonts.downloadable(chinese: false).map(\.title))
    XCTAssertFalse(english.contains { $0.title.contains("Emoji") || $0.title.contains("Symbols") })
    XCTAssertTrue(names.contains { $0.id == "family:Songti SC" })
    XCTAssertFalse(names.contains { $0.title.contains("Adelle") || $0.title.contains("Baghdad") })
  }

  func testRejectsFilesThatAreNotFonts() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("假的.ttf")
    try Data("不是字体".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    XCTAssertThrowsError(try KeyboardFonts.add(file))
  }

  func testMissingFileFallsBackToSystem() {
    XCTAssertEqual(KeyboardFonts.font(ofSize: 18, id: "file:不见了.ttf").fontName, UIFont.systemFont(ofSize: 18).fontName)
  }
}
