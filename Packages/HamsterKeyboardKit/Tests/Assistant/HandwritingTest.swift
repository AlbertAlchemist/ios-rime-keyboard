@testable import HamsterKeyboardKit
import UIKit
import XCTest

final class HandwritingTest: XCTestCase {
  func testCandidates() {
    let reading = SystemHandwriting.Reading(best: "你 ", others: "你\n伱 尔\n\n尔")
    XCTAssertEqual(SystemHandwriting.candidates(reading), ["你", "伱", "尔"])
    XCTAssertEqual(SystemHandwriting.candidates(.init(best: nil, others: nil)), [])
  }

  func testWordsAndKeys() {
    XCTAssertEqual(HandwrittenWord.words(in: "你好，ok 阳"), ["你好", "阳"])
    XCTAssertEqual(HandwrittenWord.words(in: "LT 12。"), [])
    let expected = ["阳": "yang", "女": "nv", "西安": "xi'an", "银行": "yinhang", "行长": "hangzhang", "方案": "fang'an", "重庆": "chongqing",
                    "今天去银行": "jintianquyinhang", "战略": "zhanlve", "女儿": "nv'er", "长大": "zhangda", "阳弘": "yanghong"]
    for (word, keys) in expected { XCTAssertEqual(HandwrittenWord.keys(for: word), keys) }
  }

  /// 定下来的才记：换过的记换后的，马上删掉的不记
  @MainActor
  func testLearnsOnlySettled() async throws {
    let handwriting = Handwriting(), field = UITextField()
    var learned: [String] = []
    handwriting.pause = 0.02
    handwriting.learn = { learned.append($0) }
    handwriting.read = { _ in .init(best: "干", others: "干 千") }
    func write() async throws {
      handwriting.start([InkPoint(location: .zero, time: 0)])
      handwriting.endStroke()
      try await Task.sleep(nanoseconds: 120_000_000)
    }
    try await write()
    XCTAssertEqual(learned, [])
    try await write()
    XCTAssertEqual(learned, ["干"])
    handwriting.settle(isDeleting: true)
    XCTAssertEqual(learned, ["干"])
    let proxy = Proxy(field)
    handwriting.proxy = { proxy }
    try await write()
    handwriting.choose("千")
    XCTAssertEqual(field.text, "千")
    XCTAssertEqual(learned, ["干", "千"])
    try await write()
    handwriting.close()
    XCTAssertEqual(learned, ["干", "千", "干"])
  }

  func testDrawing() {
    let strokes = [[InkPoint(location: .zero, time: 5), InkPoint(location: CGPoint(x: 9, y: 9), time: 5.1)], [], [InkPoint(location: .zero, time: 6)]]
    let drawing = SystemHandwriting.drawing(strokes)
    XCTAssertEqual(drawing.strokes.count, 2)
    XCTAssertEqual(drawing.strokes[1].path.creationDate.timeIntervalSince(drawing.strokes[0].path.creationDate), 1, accuracy: 0.01)
  }
}

private final class Proxy: NSObject, UITextDocumentProxy {
  let field: UITextField
  init(_ field: UITextField) { self.field = field }
  var documentContextBeforeInput: String? { field.text }
  var documentContextAfterInput: String? { nil }
  var selectedText: String? { nil }
  var documentInputMode: UITextInputMode? { nil }
  let documentIdentifier = UUID()
  func adjustTextPosition(byCharacterOffset offset: Int) {}
  func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
  func unmarkText() {}
  var hasText: Bool { !(field.text ?? "").isEmpty }
  func insertText(_ text: String) { field.text = (field.text ?? "") + text }
  func deleteBackward() { field.text = String((field.text ?? "").dropLast()) }
}
