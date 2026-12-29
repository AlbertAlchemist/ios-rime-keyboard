@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import UIKit
import XCTest
import ZIPFoundation

/// 打着字键盘突然没了的几种情况
@MainActor
final class EngineKeeperTest: XCTestCase {
  private final class Handler: KeyboardActionHandler {
    func canHandle(_ gesture: KeyboardGesture, on action: KeyboardAction) -> Bool { true }
    func handle(_ action: KeyboardAction) {}
    func handle(_ gesture: KeyboardGesture, on key: Key) {}
    func handleDrag(on action: KeyboardAction, from startLocation: CGPoint, to currentLocation: CGPoint) {}
    func handle(_ gesture: KeyboardGesture, on action: KeyboardAction) {}
  }

  private func makeList(_ keyboard: KeyboardContext, _ rime: RimeContext) -> (UIWindow, CandidateWordsCollectionView) {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 260))
    let list = CandidateWordsCollectionView(
      style: StandardKeyboardAppearance(keyboardContext: keyboard).candidateBarStyle,
      keyboardContext: keyboard, actionHandler: Handler(), rimeContext: rime)
    list.frame = window.bounds
    window.addSubview(list)
    window.isHidden = false
    return (window, list)
  }

  /// 这个进程现在打开着的词库锁文件。被挂起时还开着，系统就会强行结束键盘
  private var openLocks: [String] {
    (0 ..< 1024).compactMap { descriptor in
      var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
      guard fcntl(Int32(descriptor), F_GETPATH, &path) == 0 else { return nil }
      let file = String(cString: path)
      return file.hasSuffix("/LOCK") ? file : nil
    }
  }

  /// 候选词刚出来就被清空，不能还往第一个滚动
  func testCandidatesClearedAtOnce() async throws {
    let rime = RimeContext()
    let (window, list) = makeList(KeyboardContext(), rime)
    func show(_ input: String, _ words: [String]) {
      rime.userInputKey = input
      rime.suggestions = words.map { CandidateSuggestion(index: 0, label: "1", text: $0) }
    }
    for _ in 0 ..< 3 {
      show("n", ["你"])
      try await Task.sleep(nanoseconds: 50_000_000)
      // 列表还没来得及处理这一批，就已经清空了
      show("ni", ["你", "尼"])
      show("", [])
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(list.numberOfItems(inSection: 0), 0)
    window.isHidden = true
  }

  func testEngine() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "先运行 make schema")
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("EngineKeeper-\(UUID().uuidString)")
    let folders = [work.appendingPathComponent("Shared"), work.appendingPathComponent("User")]
    for (zip, folder) in zip(zips, folders) {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.unzipItem(at: zip, to: folder, pathEncoding: .utf8)
    }
    let keeper = EngineKeeper.shared, saved = (keeper.isEnabled, keeper.grace)
    defer {
      (keeper.isEnabled, keeper.grace) = saved
      Rime.shared.shutdown()
      try? FileManager.default.removeItem(at: work)
    }
    func traits() -> IRimeTraits { Rime.createTraits(sharedSupportDir: folders[0].path, userDataDir: folders[1].path) }
    Rime.shared.start(traits(), maintenance: true, fullCheck: true)
    let id = try XCTUnwrap(Rime.shared.getSchemas().map(\.schemaId).first { ["rime_frost", "wanxiang"].contains($0) })
    Rime.shared.shutdown()

    let rime = RimeContext()
    rime.currentSchema = RimeSchema(schemaId: id, schemaName: id)
    rime.makeTraits = { _ in traits() }
    rime.opensEngine = true

    // 键盘刚弹出就打字：后台在启动，主线程同时来按键
    for round in 0 ..< 12 {
      Rime.shared.shutdown()
      rime.reset()
      let start = Task.detached { await rime.start(hasFullAccess: true) }
      try await Task.sleep(nanoseconds: UInt64(round) * 8_000_000)
      for letter in ["n", "i"] { XCTAssertTrue(rime.tryHandleInputText(letter)) }
      await start.value
      XCTAssertEqual(rime.getInputKeys(), "ni", "第 \(round) 轮丢了字母")
      XCTAssertFalse(rime.suggestions.isEmpty)
    }

    // 手写的字记进词频
    func rank(_ word: String, _ keys: String) -> Int? {
      rime.reset()
      keys.forEach { _ = rime.tryHandleInputText(String($0)) }
      defer { rime.reset() }
      return rime.suggestions.firstIndex { $0.text == word }
    }
    rime.setMaximumNumberOfCandidateWords(200)
    let before = try XCTUnwrap(rank("垟", "yang"))
    var slowest = 0.0
    for _ in 0 ..< 4 {
      rime.unlearned = ["垟"]
      let start = Date()
      rime.learnNow()
      slowest = max(slowest, Date().timeIntervalSince(start))
      XCTAssertTrue(rime.userInputKey.isEmpty && rime.suggestions.isEmpty && rime.commitText.isEmpty)
      XCTAssertEqual(rime.getInputKeys(), "")
    }
    let after = try XCTUnwrap(rank("垟", "yang"))
    print("[Handwriting] 垟：第 \(before + 1) 位 → 第 \(after + 1) 位，最慢 \(Int(slowest * 1000)) 毫秒")
    XCTAssertLessThan(after, before)
    // 词库里没有的词，写过就能整个打出来；英文状态下写也记，而且还是英文
    XCTAssertNil(rank("垟弘", "yanghong"))
    rime.switchEnglishChinese()
    rime.unlearned = ["垟弘"]
    rime.learnNow()
    XCTAssertTrue(rime.asciiMode && Rime.shared.isAsciiMode())
    rime.switchEnglishChinese()
    XCTAssertNotNil(rank("垟弘", "yanghong"))
    // 手写过的「咲」：常用字和打过的字都在它前面，没打过的都在它后面。写完马上打拼音就看得到
    let suite = "EngineKeeperTest", store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    let habits = TypedCharacters.habits
    TypedCharacters.habits = { work.appendingPathComponent("none") }
    TypedCharacters.defaults = store
    WrittenWords.defaults = store
    defer {
      TypedCharacters.habits = habits
      TypedCharacters.defaults = .hamster
      WrittenWords.defaults = .hamster
      store.removePersistentDomain(forName: suite)
    }
    for busy in [false, true] {
      if busy { for _ in 0 ..< 10 { for word in ["小", "笑"] { rime.unlearned = [word]; rime.learnNow() } } }
      TypedCharacters.add("骁")
      let usual = try XCTUnwrap(rank("咲", "xiao"))
      rime.reset()
      rime.wrote("咲")
      let press = Date()
      XCTAssertTrue(rime.tryHandleInputText("x"))
      let delay = Date().timeIntervalSince(press)
      XCTAssertEqual(rime.unlearned, [])
      "iao".forEach { _ = rime.tryHandleInputText(String($0)) }
      let shown = rime.suggestions.map(\.text), place = try XCTUnwrap(shown.firstIndex(of: "咲"))
      print("[Handwriting] 咲：第 \(usual + 1) 位 → 第 \(place + 1) 位，第一个键 \(Int(delay * 1000)) 毫秒，\(shown.prefix(14))")
      for word in ["小", "笑", "校", "效", "消", "销"] { XCTAssertLessThan(try XCTUnwrap(shown.firstIndex(of: word)), place, word) }
      let above = shown[..<place].filter { $0.count == 1 && $0.unicodeScalars.allSatisfy(\.properties.isIdeographic) }
      XCTAssertEqual(above.filter { !CommonCharacters.contains($0, for: "xiao") && $0 != "骁" }, [])
      XCTAssertEqual(rime.suggestions.prefix(5).map(\.label), ["1", "2", "3", "4", "5"])
      rime.reset()
    }
    // 点它上屏的就是它；用拼音打过以后只看词频
    "xiao".forEach { _ = rime.tryHandleInputText(String($0)) }
    rime.selectSuggestion(at: try XCTUnwrap(rime.suggestions.firstIndex { $0.text == "咲" }))
    XCTAssertEqual(rime.commitText, "咲")
    XCTAssertEqual(WrittenWords["xiao"], [])
    rime.reset()

    // 正在打字时不插手，打完空下来才学
    _ = rime.tryHandleInputText("n")
    rime.learnLater("垟")
    try await Task.sleep(nanoseconds: 1_500_000_000)
    XCTAssertEqual(rime.unlearned, ["垟"])
    XCTAssertEqual(rime.getInputKeys(), "n")
    rime.reset()
    try await Task.sleep(nanoseconds: 1_600_000_000)
    XCTAssertEqual(rime.unlearned, [])

    // 收起后关掉引擎，马上又弹出来则不关
    keeper.isEnabled = true
    keeper.grace = 0.3
    let diary = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).log")
    let oldDiary = keeper.diary
    keeper.diary = diary
    defer {
      keeper.diary = oldDiary
      try? FileManager.default.removeItem(at: diary)
    }
    keeper.suspend(rime)
    keeper.resume(rime)
    try await Task.sleep(nanoseconds: 700_000_000)
    XCTAssertTrue(rime.isRunning)
    keeper.suspend(RimeContext())
    try await Task.sleep(nanoseconds: 700_000_000)
    XCTAssertTrue(rime.isRunning, "别的键盘收起不该关掉正在用的")
    XCTAssertFalse(openLocks.isEmpty)
    // App 被直接划掉时来不及关，占着的锁都要有允许挂起的标记
    for lock in openLocks {
      var value: UInt8 = 0
      XCTAssertEqual(getxattr(lock, "com.apple.runningboard.can-suspend-locked", &value, 1, 0, 0), 1, lock)
      XCTAssertNotEqual(value, 0)
    }
    rime.reset()
    rime.switchEnglishChinese()
    keeper.suspend(rime)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertFalse(rime.isRunning)
    XCTAssertEqual(openLocks, [])
    rime.reset()

    // 再打字能自己打开，还是之前的英文
    _ = rime.tryHandleInputText("n")
    XCTAssertTrue(rime.isRunning)
    XCTAssertTrue(Rime.shared.isAsciiMode())
    rime.switchEnglishChinese()

    // 没有没打完的拼音，不用等满 grace
    keeper.grace = 30
    keeper.shortGrace = 0.3
    keeper.suspend(rime, isComposing: false)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertFalse(rime.isRunning)
    XCTAssertEqual(openLocks, [])
    keeper.grace = 0.3
    rime.reset()
    _ = rime.tryHandleInputText("n")
    XCTAssertTrue(rime.isRunning)

    // 查问题的记录：开、关、锁标记都在，没有打的字
    let notes = try String(contentsOf: diary, encoding: .utf8)
    print("[Diary]\n\(notes)")
    XCTAssertTrue(notes.contains("关好了") && notes.contains("打开了"))
    XCTAssertTrue(Rime.shared.lockMarks.contains(".userdb 成功") && !Rime.shared.lockMarks.contains("错误"))
    XCTAssertFalse(notes.contains("垟"))
    rime.reset()

    // 展开的候选页：只选前半截时留着，选完就收起
    let keyboard = KeyboardContext()
    let (window, list) = makeList(keyboard, rime)
    keyboard.candidatesViewState = .expand
    "nihaoma".forEach { XCTAssertTrue(rime.tryHandleInputText(String($0))) }
    func select(_ matches: (CandidateSuggestion) -> Bool) async throws {
      try await Task.sleep(nanoseconds: 100_000_000)
      list.layoutIfNeeded()
      let position = try XCTUnwrap(rime.suggestions.firstIndex(where: matches))
      list.scrollToItem(at: IndexPath(item: position, section: 0), at: .top, animated: false)
      list.layoutIfNeeded()
      list.collectionView(list, didSelectItemAt: IndexPath(item: position, section: 0))
    }
    try await select { $0.text == "你好" }
    XCTAssertEqual(keyboard.candidatesViewState, .expand)
    try await select { _ in true }
    XCTAssertTrue(rime.userInputKey.isEmpty)
    XCTAssertEqual(keyboard.candidatesViewState, .collapse)
    window.isHidden = true
  }
}
