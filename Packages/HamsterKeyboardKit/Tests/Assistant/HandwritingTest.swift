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

  @MainActor
  func testReadings() {
    let expected: [String: [String]] = ["咲": ["xiào"], "重": ["zhòng", "chóng"], "行": ["xíng", "háng"], "乐": ["lè", "yuè"], "a": [], "银行": ["yínháng"]]
    for (word, readings) in expected { XCTAssertEqual(Readings.of(word), readings, word) }

    let suite = "HandwritingTest", store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    let habit = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
    try? "1\t你好\t世界\t1\n".write(to: habit, atomically: true, encoding: .utf8)
    let old = TypedCharacters.habits
    TypedCharacters.habits = { habit }
    TypedCharacters.defaults = store
    WrittenWords.defaults = store
    defer {
      TypedCharacters.habits = old
      TypedCharacters.defaults = .hamster
      WrittenWords.defaults = .hamster
      store.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: habit)
    }
    XCTAssertTrue(TypedCharacters.contains("你世，"))
    XCTAssertFalse(TypedCharacters.contains("咲"))
    TypedCharacters.add("咲了")
    TypedCharacters.defaults = store
    XCTAssertTrue(TypedCharacters.contains("咲了你"))

    // 多音字记在每个读音下；每串拼音只留最近两个；用拼音打过就不用管了
    WrittenWords.add("重")
    XCTAssertEqual(WrittenWords["chong"], ["重"])
    ["咲", "骁", "枭", "哮"].forEach(WrittenWords.add)
    XCTAssertEqual(WrittenWords["xiao"], ["哮", "枭"])
    func order(_ list: String, _ words: [String]) -> String { WrittenWords.place(list.map(String.init), words, for: "xiao", text: { $0 }).joined() }
    // 越过没打过的「骁」「魈」，停在常用字后面
    XCTAssertEqual(order("小笑校骁魈枭", ["枭"]), "小笑校枭骁魈")
    // 引擎排得太前也不压常用字，没打过的「骁」让到后面
    XCTAssertEqual(order("枭小骁笑魈", ["枭"]), "小笑枭骁魈")
    // 打过的「咲」虽然生僻，也在它前面
    XCTAssertEqual(order("小魈咲骁枭哮", ["哮", "枭"]), "小咲哮枭魈骁")
    XCTAssertEqual(order("小", ["枭"]), "小")
    TypedCharacters.add("枭")
    XCTAssertEqual(WrittenWords["xiao"], ["哮"])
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
