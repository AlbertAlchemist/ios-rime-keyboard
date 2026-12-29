@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import XCTest
import ZIPFoundation

@MainActor
final class KeyCorrectionTest: XCTestCase {
  /// 标准 26 键的位置，键宽 40、高 54
  private let keys: [KeyCorrection.Key] = zip(["qwertyuiop", "asdfghjkl", "zxcvbnm"], [0.0, 20, 60]).enumerated().flatMap { row, line in
    line.0.enumerated().map { KeyCorrection.Key(letter: $1, frame: CGRect(x: line.1 + Double($0) * 40, y: Double(row) * 54, width: 40, height: 54)) }
  }

  /// 按在 letter 键上，往右偏 lean 个键宽
  private func press(_ letter: Character, lean: Double = 0, typed: String?) -> KeyTouch {
    let key = keys.first { $0.letter == letter }!
    return KeyCorrection.resolve(CGPoint(x: key.frame.midX + lean * 40, y: key.frame.midY), nearest: key, keys: keys, typed: typed)
  }

  func testKeyArea() {
    // 交界处按拼音归位
    XCTAssertEqual(press("s", lean: -0.45, typed: "nih").letter, "a")
    // 按在键中间的永远不动
    XCTAssertEqual(press("s", lean: -0.2, typed: "nih"), KeyTouch(letter: "s"))
    XCTAssertEqual(press("s", typed: "nih").letter, "s")
    // 两个都说得过去时不动
    XCTAssertEqual(press("s", lean: -0.45, typed: "").letter, "s")
    // 关掉这一层时只记录，不改判
    let touch = press("s", lean: -0.45, typed: nil)
    XCTAssertEqual(touch.letter, "s")
    XCTAssertEqual(touch.alternates.first?.letter, "a")
    // 正常打字时，每个键都按正，结果必须原样
    for text in ["nihao", "zhongguo", "xianzai", "hello", "wmqcf"] {
      var typed = ""
      for letter in text {
        XCTAssertEqual(press(letter, lean: 0.25, typed: typed).letter, letter)
        typed.append(letter)
      }
    }
  }

  func testTypoTracker() {
    func type(_ presses: [(Character, Double)]) -> TypoTracker {
      var tracker = TypoTracker(), typed = ""
      for (letter, lean) in presses {
        tracker.note(press(letter, lean: lean, typed: nil))
        typed.append(letter)
        tracker.align(with: typed)
      }
      return tracker
    }
    XCTAssertEqual(type([("n", 0), ("i", 0), ("h", 0), ("s", -0.4)]).corrected(), "niha")
    // 错在前面，后来才看出来
    XCTAssertEqual(type([("n", 0), ("i", 0), ("h", 0), ("s", -0.4), ("o", 0), ("m", 0), ("a", 0)]).corrected(), "nihaoma")
    // 按得很正，就当是故意的
    XCTAssertNil(type([("n", 0), ("i", 0), ("h", 0), ("s", 0)]).corrected())
    // 本来就是拼音，不管
    XCTAssertNil(type([("w", 0.4), ("o", 0.4)]).corrected())
    // 退格后重打，旧的记录不能留下
    var tracker = type([("n", 0), ("i", 0), ("h", 0), ("s", -0.4)])
    tracker.align(with: "nih")
    XCTAssertEqual(tracker.touches.count, 3)
    tracker.align(with: "nihs")
    XCTAssertNil(tracker.corrected())
  }

  /// 在真的输入法里走一遍：首选不变、候选补在后面、选了能上屏，并量用时
  func testCorrectionInRime() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "先运行 make schema")
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("KeyCorrection-\(UUID().uuidString)")
    let folders = [work.appendingPathComponent("Shared"), work.appendingPathComponent("User")]
    for (zip, folder) in zip(zips, folders) {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.unzipItem(at: zip, to: folder, pathEncoding: .utf8)
    }
    defer { Rime.shared.shutdown(); try? FileManager.default.removeItem(at: work) }
    Rime.shared.start(Rime.createTraits(sharedSupportDir: folders[0].path, userDataDir: folders[1].path), maintenance: true, fullCheck: true)
    let id = Rime.shared.getSchemas().map(\.schemaId).first { ["rime_frost", "wanxiang"].contains($0) }!
    XCTAssertTrue(Rime.shared.setSchema(id))

    let saved = AssistantSettings.suggestsNeighborKeys
    defer { AssistantSettings.suggestsNeighborKeys = saved }
    let context = RimeContext()
    context.currentSchema = RimeSchema(schemaId: id, schemaName: id)

    func type(_ presses: [(Character, Double)]) -> TimeInterval {
      context.reset()
      var slowest = 0.0
      for (letter, lean) in presses {
        context.typos.note(press(letter, lean: lean, typed: nil))
        let start = Date()
        XCTAssertTrue(context.tryHandleInputText(String(letter)))
        slowest = max(slowest, Date().timeIntervalSince(start))
      }
      return slowest
    }
    let typo: [(Character, Double)] = [("n", 0), ("i", 0), ("h", 0), ("s", -0.4), ("o", 0)]

    AssistantSettings.suggestsNeighborKeys = false
    var before = type(typo)
    before = type(typo)
    let plain = context.suggestions.map(\.text)
    XCTAssertFalse(plain.prefix(3).contains("你好"))

    AssistantSettings.suggestsNeighborKeys = true
    let after = type(typo)
    print("[KeyCorrection] \(id) 单键最慢：关 \(Int(before * 1000)) 毫秒，开 \(Int(after * 1000)) 毫秒；候选 \(context.suggestions.prefix(4).map(\.text))")
    XCTAssertEqual(context.suggestions.first?.text, plain.first)
    XCTAssertEqual(context.getInputKeys(), "nihso")
    XCTAssertEqual(context.suggestions.filter { $0.additionalInfo.isEmpty }.map(\.text), plain)
    let position = try XCTUnwrap(context.suggestions.firstIndex { $0.text == "你好" })
    XCTAssertTrue((1 ... 2).contains(position))
    context.selectSuggestion(at: position)
    XCTAssertEqual(context.commitText, "你好")
    // 还没写进输入框就接着打下一个字母，刚选的词不能丢
    XCTAssertTrue(context.tryHandleInputText("w"))
    XCTAssertEqual(context.commitText, "你好")
    context.resetCommitText()

    // 打对的时候什么都不多出来
    _ = type("nihao".map { ($0, 0.4) })
    XCTAssertTrue(context.suggestions.allSatisfy { $0.additionalInfo.isEmpty })
  }
}
