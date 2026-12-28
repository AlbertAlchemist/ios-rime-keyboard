@testable import HamsterKeyboardKit
import HamsterKit
import UIKit
import XCTest

/// 模拟输入框：和系统一样，一次只给光标所在段落的前后文
private final class FakeDocument: NSObject, UITextDocumentProxy {
  var text: String
  var cursor: Int
  init(_ text: String, cursor: Int) { self.text = text; self.cursor = cursor }

  private var units: [UInt16] { Array(text.utf16) }
  var documentContextBeforeInput: String? {
    let part = String(decoding: units[..<cursor], as: UTF16.self)
    return part.components(separatedBy: "\n").last
  }
  var documentContextAfterInput: String? {
    let part = String(decoding: units[cursor...], as: UTF16.self)
    // 光标在段尾时能看到后面的换行
    return part.hasPrefix("\n") ? "\n" : part.components(separatedBy: "\n").first
  }
  var selectedText: String?
  var documentInputMode: UITextInputMode?
  var documentIdentifier = UUID()
  var hasText: Bool { !text.isEmpty }
  func adjustTextPosition(byCharacterOffset offset: Int) { cursor = min(max(cursor + offset, 0), units.count) }
  func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
  func unmarkText() {}
  func insertText(_ new: String) {
    text = String(decoding: units[..<cursor], as: UTF16.self) + new + String(decoding: units[cursor...], as: UTF16.self)
    cursor += new.utf16.count
  }
  func deleteBackward() {
    let before = String(decoding: units[..<cursor], as: UTF16.self)
    guard !before.isEmpty else { return }
    let kept = String(before.dropLast())
    text = kept + String(decoding: units[cursor...], as: UTF16.self)
    cursor = kept.utf16.count
  }
}

@MainActor
final class AssistantKeyboardTest: XCTestCase {
  /// 随包附带的默认配置必须能读：读不了的话首次启动的部署会中断，键盘打不出中文
  func testBundledConfiguration() throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let path = root.appendingPathComponent("Resources/SharedSupport/hamster.yaml")
    let config = try HamsterConfigurationRepositories.shared.loadFromYAML(path)
    XCTAssertEqual(config.keyboards?.map(\.name), ["苹果风格", "苹果风格符号1", "苹果风格符号2"])
    XCTAssertEqual(config.keyboard?.useKeyboardType, "custom(苹果风格)")
    XCTAssertEqual(config.keyboard?.enableColorSchema, true)
    XCTAssertEqual(config.rime?.overrideDictFiles, false)
    // 键盘进程读的是 plist，来回一趟不能丢东西
    let data = try PropertyListEncoder().encode(config)
    XCTAssertEqual(try PropertyListDecoder().decode(HamsterConfiguration.self, from: data), config)
  }

  private let samples = ["一段话", "第一段\n第二段😀\n\n\n第三段 end", "\n开头是空行", "结尾是空行\n\n"]

  func testReadAll() async {
    for text in samples {
      for cursor in [0, 1, text.utf16.count] {
        let document = FakeDocument(text, cursor: cursor)
        let read = await WholeDocument(proxy: document).readAll()
        XCTAssertEqual(read, text)
        XCTAssertEqual(document.text, text)
        XCTAssertEqual(document.cursor, text.utf16.count)
      }
    }
  }

  func testDeleteAll() async {
    for text in samples {
      let document = FakeDocument(text, cursor: 1)
      await WholeDocument(proxy: document).deleteAll()
      XCTAssertEqual(document.text, "")
    }
  }

  /// 默认配置里的苹果布局要能读出来
  func testDefaultConfiguration() throws {
    let root = URL(fileURLWithPath: #filePath).pathComponents.dropLast(5).joined(separator: "/")
    let file = URL(fileURLWithPath: root + "/Resources/SharedSupport/hamster.yaml")
    let configuration = try HamsterConfigurationRepositories.shared.loadFromYAML(file)
    XCTAssertEqual(configuration.keyboards?.map(\.name), ["苹果风格", "苹果风格符号1", "苹果风格符号2"])
    XCTAssertEqual(configuration.keyboard?.useKeyboardType?.keyboardType, .custom(named: "苹果风格"))
    let keys = try XCTUnwrap(configuration.keyboards?[0].rows[3].keys)
    XCTAssertTrue(keys.contains { $0.action == .space })
    XCTAssertTrue(keys.contains { $0.swipe.first?.action == .shortCommand(.switchChineseOrEnglish) })
    XCTAssertTrue(configuration.keyboard?.colorSchemas?.contains { $0.schemaName == "apple_dark" } ?? false)
    // 键盘读的是这种格式
    let data = try PropertyListEncoder().encode(configuration)
    XCTAssertEqual(try PropertyListDecoder().decode(HamsterConfiguration.self, from: data).keyboards, configuration.keyboards)
  }

  func testVoiceLevel() {
    XCTAssertEqual(VoiceInput.level(of: Data(count: 3200)), 0)
    let loud = Data((0 ..< 1600).flatMap { _ in [UInt8(0xFF), UInt8(0x3F)] })
    XCTAssertGreaterThan(VoiceInput.level(of: loud), 0.9)
  }
}
