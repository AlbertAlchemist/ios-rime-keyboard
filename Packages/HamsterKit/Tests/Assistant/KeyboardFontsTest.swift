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

  func testFindsJournalDownload() {
    let html = #"<a href="https://www.fontourist.com?fontourist_download=68&#038;nonce=5d113d8ccd" class="x">Download font</a>"#
    XCTAssertEqual(JournalFont.link(in: html)?.absoluteString, "https://www.fontourist.com?fontourist_download=68&nonce=5d113d8ccd")
    XCTAssertNil(JournalFont.link(in: "https://example.com?fontourist_download=68&nonce=5d113d8ccd"))
    XCTAssertThrowsError(try JournalFont.unpack(Data("不是压缩包".utf8), to: FileManager.default.temporaryDirectory))
  }

  /// 小写字母太小的字体要放大，补上的汉字保持原来的大小
  func testSmallLettersAreEnlarged() {
    let plain = UIFont.systemFont(ofSize: 20)
    XCTAssertFalse(KeyboardFonts.hasLongTails(plain))
    func width(_ text: String, _ font: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
    let small = KeyboardFonts.installed().map(\.id).first { UIFont(name: String($0.dropFirst(7)), size: 20).map { $0.xHeight / plain.xHeight < 0.7 } == true }
    let font = KeyboardFonts.font(ofSize: 20, id: small ?? "")
    print("小字母字体：", small ?? "没有", font.pointSize, font.xHeight / plain.xHeight, width("换", font), width("换", plain))
    XCTAssertGreaterThan(font.pointSize, 20)
    XCTAssertEqual(width("换", font), width("换", plain), accuracy: 1)
  }

  /// 真的去作者网站下载一次。平时不跑，免得老去打扰
  func testDownloadsJournal() async throws {
    try XCTSkipUnless(FileManager.default.fileExists(atPath: "/private/tmp/yang-build/try-journal"))
    try? FileManager.default.removeItem(at: JournalFont.folder)
    XCTAssertTrue(KeyboardFonts.needsDownload("journal"))
    try await JournalFont.download()
    let font = KeyboardFonts.font(ofSize: 20, weight: .bold, id: "journal")
    print("Journal：", font.fontName, font.pointSize)
    XCTAssertEqual(font.fontName, "JournalFS-Bold")
    XCTAssertGreaterThan(font.pointSize, 20)
    XCTAssertTrue(KeyboardFonts.hasLongTails(font))
  }

  func testMissingFileFallsBackToSystem() {
    XCTAssertEqual(KeyboardFonts.font(ofSize: 18, id: "file:不见了.ttf").fontName, UIFont.systemFont(ofSize: 18).fontName)
  }
}
