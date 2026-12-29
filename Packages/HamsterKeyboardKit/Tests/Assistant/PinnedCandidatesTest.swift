@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import UIKit
import XCTest
import ZIPFoundation

/// 长按整理候选词：拖动固定、减号忘掉
@MainActor
final class PinnedCandidatesTest: XCTestCase {
  private final class Handler: KeyboardActionHandler {
    func canHandle(_ gesture: KeyboardGesture, on action: KeyboardAction) -> Bool { true }
    func handle(_ action: KeyboardAction) {}
    func handle(_ gesture: KeyboardGesture, on key: Key) {}
    func handleDrag(on action: KeyboardAction, from startLocation: CGPoint, to currentLocation: CGPoint) {}
    func handle(_ gesture: KeyboardGesture, on action: KeyboardAction) {}
  }

  private let suite = "PinnedCandidatesTest"

  override func setUp() async throws {
    PinnedCandidates.defaults = UserDefaults(suiteName: suite)!
    PinnedCandidates.defaults.removePersistentDomain(forName: suite)
  }

  override func tearDown() async throws {
    PinnedCandidates.defaults.removePersistentDomain(forName: suite)
    PinnedCandidates.defaults = .hamster
  }

  func testArrange() {
    func order(_ places: PinnedCandidates.Places, _ list: String = "完我为无") -> String {
      PinnedCandidates.arrange(list.map(String.init), places: places, text: { $0 }).joined()
    }
    XCTAssertEqual(order([:]), "完我为无")
    XCTAssertEqual(order(["我": 0]), "我完为无")
    // 词频变了，固定的不动，其他的照常
    XCTAssertEqual(order(["我": 0], "无为完我"), "我无为完")
    XCTAssertEqual(order(["我": 1, "无": 0]), "无我完为")
    XCTAssertEqual(order(["我": 9, "没有": 0]), "完为无我")

    let first = PinnedCandidates.places([:], moving: "我", in: ["我", "完", "为"])
    XCTAssertEqual(first, ["我": 0])
    // 后来又把「为」拖到最前，「我」跟着退一位
    XCTAssertEqual(PinnedCandidates.places(first, moving: "为", in: ["为", "我", "完"]), ["为": 0, "我": 1])
  }

  func testStore() {
    PinnedCandidates["w"]["我"] = 0
    PinnedCandidates["wo"]["窝"] = 2
    XCTAssertEqual(PinnedCandidates["w"], ["我": 0])
    PinnedCandidates["w"]["我"] = nil
    XCTAssertEqual(PinnedCandidates["w"], [:])
    XCTAssertEqual(PinnedCandidates["wo"], ["窝": 2])
  }

  func testHabitFile() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Habit-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let habit = folder.appendingPathComponent("habit.txt"), english = folder.appendingPathComponent("en_habit.txt")
    try "1\t你好\t蜗牛\t1\n1\t说你好\t蜗牛\t1\n1\t你好\t世界\t1\n1\t再见\t蜗牛\t1\n1\ten:good\tday\t1\n".write(to: habit, atomically: true, encoding: .utf8)
    try "1\tDon't\t1\n1\tdone\t2\n".write(to: english, atomically: true, encoding: .utf8)
    HabitFile.forget("蜗牛", after: "你好", in: folder)
    HabitFile.forget("day", after: "Good", in: folder)
    HabitFile.forget("dont", after: nil, in: folder)
    HabitFile.forget("世界", after: nil, in: folder)
    XCTAssertEqual(try String(contentsOf: habit, encoding: .utf8), "1\t你好\t世界\t1\n1\t再见\t蜗牛\t1\n")
    XCTAssertEqual(try String(contentsOf: english, encoding: .utf8), "1\tdone\t2\n")
  }

  func testArrangerView() async throws {
    let keyboard = KeyboardContext(), rime = RimeContext()
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 60))
    let list = CandidateWordsCollectionView(
      style: StandardKeyboardAppearance(keyboardContext: keyboard).candidateBarStyle,
      keyboardContext: keyboard, actionHandler: Handler(), rimeContext: rime)
    list.frame = window.bounds
    window.addSubview(list)
    window.isHidden = false
    defer { window.isHidden = true }
    rime.suggestions = ["完", "我", "为什么", "无"].enumerated().map { CandidateSuggestion(index: $0.offset, label: "\($0.offset + 1)", text: $0.element, isAutocomplete: $0.offset == 0) }
    try await Task.sleep(nanoseconds: 100_000_000)
    list.layoutIfNeeded()

    var felt: [CandidateArranger.Feeling] = [], states: [Bool] = []
    list.arranger.onFeel = { felt.append($0) }
    list.arranger.onChange = { states.append($0) }
    list.arranger.start()
    let cells = list.visibleCells.compactMap { $0 as? CandidateWordCell }
    XCTAssertEqual(cells.count, 4)
    XCTAssertTrue(cells.allSatisfy { $0.layer.animation(forKey: "jiggle") != nil || UIAccessibility.isReduceMotionEnabled })
    XCTAssertTrue(cells.allSatisfy { cell in cell.subviews.contains { $0 is UIButton && !$0.isHidden } })
    window.layoutIfNeeded()
    cells.forEach { $0.layoutIfNeeded() }
    // 减号在右上角，手指点得到
    let cell = try XCTUnwrap(cells.first)
    XCTAssertTrue(cell.hitTest(CGPoint(x: cell.bounds.maxX - 9, y: 8), with: nil) is UIButton)
    XCTAssertFalse(cell.hitTest(CGPoint(x: 8, y: cell.bounds.maxY - 6), with: nil) is UIButton)

    list.arranger.move(1, 0)
    list.layoutIfNeeded()
    XCTAssertEqual(list.items.map(\.text), ["我", "完", "为什么", "无"])
    XCTAssertEqual(rime.suggestions.first?.text, "完", "整理好之前不动原来的")
    list.arranger.finish()
    XCTAssertEqual(rime.suggestions.map(\.text), ["我", "完", "为什么", "无"])
    XCTAssertEqual(rime.suggestions.map(\.isAutocomplete), [true, false, false, false])
    XCTAssertEqual(rime.suggestions.map(\.index), [1, 0, 2, 3], "选词仍要用引擎里的编号")
    XCTAssertEqual(felt, [.start, .cross])
    XCTAssertEqual(states, [true, false])

    // 首选的底色跟到第一个
    func highlighted() -> [Int] {
      list.layoutIfNeeded()
      return list.indexPathsForVisibleItems.sorted().filter { path in
        guard let cell = list.cellForItem(at: path) else { return false }
        cell.layoutIfNeeded()
        return cell.backgroundConfiguration?.cornerRadius ?? 0 > 0
      }.map(\.item)
    }
    try await Task.sleep(nanoseconds: 700_000_000)
    XCTAssertEqual(highlighted(), [0])

    // 用手指走一遍：按住第四个，拖到最左边松手
    PinnedCandidates["→前文"] = [:]
    rime.lastCommitted = "前文"
    felt = []
    let from = try XCTUnwrap(list.layoutAttributesForItem(at: IndexPath(item: 3, section: 0))?.center)
    list.arranger.track(.began, at: from)
    XCTAssertTrue(list.arranger.isActive)
    var x = from.x
    while x > 8 {
      x -= 6
      list.arranger.track(.changed, at: CGPoint(x: x, y: from.y))
      list.layoutIfNeeded()
    }
    list.arranger.track(.ended, at: CGPoint(x: x, y: from.y))
    XCTAssertEqual(list.items.map(\.text), ["无", "我", "完", "为什么"])
    XCTAssertEqual(felt, [.start, .cross, .cross, .cross, .drop])
    XCTAssertEqual(PinnedCandidates["→前文"], ["无": 0])
    try await Task.sleep(nanoseconds: 500_000_000)
    XCTAssertTrue(list.visibleCells.allSatisfy { ($0 as? CandidateWordCell)?.isLifted == false })
    list.arranger.finish()
    try await Task.sleep(nanoseconds: 700_000_000)
    XCTAssertEqual(highlighted(), [0])

    // 在 App 里点一下别处也算整理好；刚开始时晚到的通知不算
    list.arranger.start()
    rime.hostTouched.send()
    XCTAssertTrue(list.arranger.isActive)
    try await Task.sleep(nanoseconds: 350_000_000)
    rime.hostTouched.send()
    XCTAssertFalse(list.arranger.isActive)
    XCTAssertEqual(PinnedCandidates["→前文"], ["无": 0])

    // 接着打字，显示的必须是新词
    func shown() -> [String] {
      list.layoutIfNeeded()
      return list.indexPathsForVisibleItems.sorted().compactMap { (list.cellForItem(at: $0) as? CandidateWordCell)?.accessibilityLabel }
    }
    rime.suggestions = ["去", "起", "其"].enumerated().map { CandidateSuggestion(index: $0.offset, label: "", text: $0.element, isAutocomplete: $0.offset == 0) }
    try await Task.sleep(nanoseconds: 300_000_000)
    XCTAssertEqual(shown(), ["去", "起", "其"])

    // 整理到一半又打字
    list.arranger.start()
    rime.suggestions = []
    try await Task.sleep(nanoseconds: 100_000_000)
    XCTAssertFalse(list.arranger.isActive)
    XCTAssertEqual(list.numberOfItems(inSection: 0), 0)
  }

  func testInEngine() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "先运行 make schema")
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("Pinned-\(UUID().uuidString)")
    let folders = [work.appendingPathComponent("Shared"), work.appendingPathComponent("User")]
    for (zip, folder) in zip(zips, folders) {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.unzipItem(at: zip, to: folder, pathEncoding: .utf8)
    }
    defer { Rime.shared.shutdown(); try? FileManager.default.removeItem(at: work) }
    Rime.shared.start(Rime.createTraits(sharedSupportDir: folders[0].path, userDataDir: folders[1].path), maintenance: true, fullCheck: true)
    let id = try XCTUnwrap(Rime.shared.getSchemas().map(\.schemaId).first { $0 == "rime_frost" })
    XCTAssertTrue(Rime.shared.setSchema(id))
    let rime = RimeContext()
    rime.currentSchema = RimeSchema(schemaId: id, schemaName: id)

    func type(_ keys: String) {
      rime.reset()
      rime.resetCommitText()
      for key in keys { XCTAssertTrue(rime.tryHandleInputText(String(key))) }
    }
    func words() -> [String] { rime.suggestions.map(\.text) }
    /// 拖动：把一个词放到某个位置
    func drag(_ word: String, to place: Int) throws {
      var list = rime.suggestions
      let item = list.remove(at: try XCTUnwrap(list.firstIndex { $0.text == word }))
      list.insert(item, at: place)
      rime.pin(item, in: list)
    }

    // 固定到第一个：重新打出来就在第一个，空格上屏的也是它
    type("w")
    let natural = words()
    let chosen = natural[4]
    try drag(chosen, to: 0)
    type("w")
    XCTAssertEqual(words().first, chosen)
    XCTAssertEqual(words().dropFirst().prefix(4), natural.prefix(4))
    XCTAssertEqual(rime.suggestions.filter(\.isAutocomplete).map(\.text), [chosen])
    XCTAssertTrue(rime.tryHandleInputCode(XK_space))
    XCTAssertEqual(rime.commitText, chosen)
    // 数字键和点选也跟着看到的顺序
    type("w")
    XCTAssertTrue(rime.tryHandleInputText("2"))
    XCTAssertEqual(rime.commitText, natural[0])
    // 别的编码不受影响
    type("wo")
    XCTAssertEqual(words().first, "我")
    // 原本排得很后面的也能固定
    let far = try XCTUnwrap(Rime.shared.candidateListWithIndex(index: 0, andCount: 130).last?.text)
    PinnedCandidates["wo"] = [far: 0]
    type("wo")
    XCTAssertEqual(words().first, far)
    rime.selectSuggestion(at: 0)
    XCTAssertEqual(rime.commitText, far)
    PinnedCandidates["wo"] = [:]

    // 学来的词频：选几次「蜗」就靠前，点减号回到原位
    type("wo")
    let before = try XCTUnwrap(words().firstIndex(of: "蜗"))
    for _ in 0 ..< 4 {
      type("wo")
      rime.selectSuggestion(at: try XCTUnwrap(words().firstIndex(of: "蜗")))
    }
    type("wo")
    let learned = try XCTUnwrap(words().firstIndex(of: "蜗"))
    XCTAssertLessThan(learned, before)
    PinnedCandidates["wo"] = ["蜗": 0]
    let list = rime.currentCandidates()
    XCTAssertEqual(list.first?.text, "蜗")
    let after = rime.forget(list[0], in: list).map(\.text)
    XCTAssertGreaterThan(try XCTUnwrap(after.firstIndex(of: "蜗")), learned)
    XCTAssertEqual(PinnedCandidates["wo"], [:])
    type("wo")
    print("[Pinned] 蜗 原来第 \(before + 1)，学会后第 \(learned + 1)，忘掉后第 \((words().firstIndex(of: "蜗") ?? -2) + 1)")
    XCTAssertGreaterThan(try XCTUnwrap(words().firstIndex(of: "蜗")), learned)

    // 自己造的词，忘掉就没有了
    type("boshiyang")
    while !rime.userInputKey.isEmpty {
      let rest = "博世阳".dropFirst(rime.userInputKey.filter { !$0.isASCII }.count)
      let hit = try XCTUnwrap(rime.suggestions.firstIndex { $0.text == String(rest.prefix(1)) }, "\(words())")
      rime.selectSuggestion(at: hit)
    }
    type("boshiyang")
    XCTAssertTrue(words().contains("博世阳"), "\(words().prefix(5))")
    let made = try XCTUnwrap(rime.suggestions.first { $0.text == "博世阳" })
    XCTAssertFalse(rime.forget(made, in: rime.suggestions).map(\.text).contains("博世阳"))
    type("boshiyang")
    XCTAssertFalse(words().contains("博世阳"))

    // 联想的习惯：同一个前文后面接过两次就排第一，忘掉以后不再排第一
    func predict(_ keys: String) { type(keys); rime.selectSuggestion(at: 0) }
    predict("nihao")
    XCTAssertTrue(rime.isPredicting, "没有联想词")
    func follow() throws {
      type("nihao"); rime.selectSuggestion(at: 0)
      for key in "woniu" { XCTAssertTrue(rime.tryHandleInputText(String(key))) }
      rime.selectSuggestion(at: try XCTUnwrap(words().firstIndex(of: "蜗牛")))
    }
    // 每次都从断开的前文开始，前文才会都是「你好」
    for _ in 0 ..< 3 { rime.reset(); _ = rime.tryHandleInputText("n"); rime.reset(); try follow() }
    func habit() -> String { (try? String(contentsOf: folders[1].appendingPathComponent("lua/habit.txt"), encoding: .utf8)) ?? "" }
    XCTAssertTrue(habit().contains("你好\t蜗牛\t"), habit())
    predict("nihao")
    let item = try XCTUnwrap(rime.suggestions.first { $0.text == "蜗牛" }, "\(words())")
    let rest = rime.forget(item, in: rime.suggestions)
    XCTAssertEqual(rest.last?.text, "蜗牛")
    XCTAssertFalse(habit().contains("你好\t蜗牛\t"), habit())
    // 联想词也能固定顺序
    let wanted = try XCTUnwrap(words().dropFirst(2).first)
    try drag(wanted, to: 0)
    predict("nihao")
    XCTAssertEqual(words().first, wanted)
  }
}
