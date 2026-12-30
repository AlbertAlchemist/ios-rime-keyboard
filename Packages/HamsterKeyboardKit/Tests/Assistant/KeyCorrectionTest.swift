@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import XCTest
import ZIPFoundation

@MainActor
final class KeyCorrectionTest: XCTestCase {
  private let suite = "KeyCorrectionTest"
  private var saved = (true, true)

  override func setUp() async throws {
    saved = (AssistantSettings.suggestsNeighborKeys, AssistantSettings.autoCorrects)
    AssistantSettings.suggestsNeighborKeys = true
    AssistantSettings.autoCorrects = true
    let store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    KeptInputs.defaults = store
    PinnedCandidates.defaults = store
  }

  override func tearDown() async throws {
    (AssistantSettings.suggestsNeighborKeys, AssistantSettings.autoCorrects) = saved
    UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
    KeptInputs.defaults = .hamster
    PinnedCandidates.defaults = .hamster
  }

  /// 标准 26 键的位置，键宽 40、高 54
  private let keys: [KeyCorrection.Key] = zip(["qwertyuiop", "asdfghjkl", "zxcvbnm"], [0.0, 20, 60]).enumerated().flatMap { row, line in
    line.0.utf8.enumerated().map { KeyCorrection.Key(letter: $1, frame: CGRect(x: line.1 + Double($0) * 40, y: Double(row) * 54, width: 40, height: 54)) }
  }

  private func key(_ letter: Character) -> KeyCorrection.Key { keys.first { $0.letter == letter.asciiValue }! }

  /// 按在 letter 键上，往右偏 lean 个键宽
  private func press(_ letter: Character, _ lean: Double = 0) -> KeyTouch {
    let key = key(Character(letter.lowercased()))
    return KeyCorrection.touch(CGPoint(x: key.frame.midX + lean * 40, y: key.frame.midY), on: key, keys: keys)
  }

  /// "nihs<o"：< 是前一个键按偏到左边，> 是偏到右边
  private func presses(_ text: String) -> [(Character, KeyTouch)] {
    var result: [(Character, KeyTouch)] = []
    for letter in text {
      switch letter {
      case "<", ">":
        let last = result.removeLast().0
        result.append((last, press(last, letter == "<" ? -0.48 : 0.48)))
      default: result.append((letter, press(letter)))
      }
    }
    return result
  }

  private func fix(_ text: String) -> KeyCorrection.Fix? { KeyCorrection.pinyin(presses(text).map(\.1)) }

  func testTouch() {
    let middle = press("s")
    XCTAssertTrue(middle.isCentered)
    XCTAssertEqual(middle.cost(of: UInt8(ascii: "s")), 0)
    XCTAssertGreaterThan(middle.cost(of: UInt8(ascii: "a")), 3)
    let left = press("s", -0.48)
    XCTAssertFalse(left.isCentered)
    XCTAssertLessThan(left.cost(of: UInt8(ascii: "a")), 0.5)
  }

  func testPinyin() throws {
    let words = try XCTUnwrap(WordTrie.pinyin)
    XCTAssertTrue(words.contains("nihao".utf8))
    XCTAssertFalse(words.contains("nihso".utf8))

    XCTAssertEqual(fix("nihs<o"), .init(text: "nihao", isSure: true))
    // 错在前面，后来才看出来；一句里错好几下
    XCTAssertEqual(fix("womeb>mingtu>anquchig<an")?.text, "womenmingtianquchifan")
    // 错了也是拼音，但换一下通顺得多
    XCTAssertEqual(fix("womr<nqu")?.text, "womenqu")
    // 按得很正，就当是故意的
    XCTAssertNil(fix("nihso"))
    // 只打声母的简拼
    for text in ["nb>", "wsm>", "yyds>", "hhh>", "zmb>"] { XCTAssertNil(fix(text), text) }
    // 打对了，按得有点偏也不改
    for text in ["wo<", "ni>hao<", "jintian>tian<qi", "zhe<ge", "shi>jian<"] { XCTAssertNil(fix(text), text) }
  }

  /// 平常打字的散布，和 Python 里模拟的结果对上；顺便量用时
  func testAccuracy() {
    struct Noise: RandomNumberGenerator {
      var state: UInt64
      mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
      }
    }
    var noise = Noise(state: 1)
    func gauss(_ spread: Double) -> Double {
      spread * (-2 * log(Double.random(in: 1e-9 ..< 1, using: &noise))).squareRoot() * cos(2 * .pi * Double.random(in: 0 ..< 1, using: &noise))
    }
    let sentences = ["jintianwanshangchishenme", "womingtianyaoqushanghai", "nizaiganshenmene", "zhegewentiwobuzhidao", "wanshangyiqichifanba",
                     "wogangcaizaikaihui", "mingtiantianqizenmeyang", "womensandianjianba", "haodewozhidaole", "nishenmeshihouhuilai"]
    var right = 0, before = 0, total = 0, slowest = 0.0
    for sentence in sentences {
      for _ in 0 ..< 6 {
        let touches = sentence.map { letter -> KeyTouch in
          let frame = key(letter).frame
          let point = CGPoint(x: frame.midX + gauss(0.27) * 40, y: frame.midY + gauss(0.24) * 54)
          let hit = keys.min { a, b in
            let row = { (key: KeyCorrection.Key) in max(0, abs(key.frame.midY - point.y) - 27) * 1000 + abs(key.frame.midX - point.x) }
            return row(a) < row(b)
          }!
          return KeyCorrection.touch(point, on: hit, keys: keys)
        }
        let raw = String(decoding: touches.map(\.letter), as: UTF8.self)
        // 像真的打字那样一个一个加
        var fixed: KeyCorrection.Fix?
        for count in 1 ... touches.count {
          let start = Date()
          fixed = KeyCorrection.pinyin(Array(touches.prefix(count)))
          slowest = max(slowest, Date().timeIntervalSince(start))
        }
        total += 1
        before += raw == sentence ? 1 : 0
        right += (fixed?.isSure == true ? fixed!.text : raw) == sentence ? 1 : 0
      }
    }
    print("[KeyCorrection] \(total) 句：原样对 \(before)，改后对 \(right)，单键最慢 \(Int(slowest * 1000)) 毫秒")
    XCTAssertGreaterThan(Double(right) / Double(total), 0.8)
  }

  func testTypoTracker() {
    var tracker = TypoTracker()
    var typed = ""
    for (letter, touch) in presses("nihs<") {
      tracker.note(touch)
      typed.append(letter)
      tracker.align(with: typed)
    }
    XCTAssertFalse(tracker.touches[3].isCentered)
    // 退格后重打，旧的记录不能留下
    tracker.align(with: "nih")
    XCTAssertEqual(tracker.touches.count, 3)
    tracker.align(with: "nihs")
    XCTAssertTrue(tracker.touches[3].isCentered)
    // 大写也对得上
    tracker.align(with: "")
    tracker.note(press("T", 0.48))
    tracker.align(with: "T")
    XCTAssertFalse(tracker.touches[0].isCentered)
  }

  // MARK: 英文

  private var lua: URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    return root.appendingPathComponent("Resources/rime-addon/lua")
  }

  func testEnglish() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("English-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for name in ["en_words.txt", "en_bigrams.txt"] { try FileManager.default.copyItem(at: lua.appendingPathComponent(name), to: folder.appendingPathComponent(name)) }
    let english = try XCTUnwrap(EnglishCorrection(folder: folder))
    func fix(_ text: String, after before: String = "") -> String? {
      let presses = presses(text)
      guard let context = EnglishCorrection.Context(before) else { return nil }
      return english.correction(of: String(presses.map(\.0)), touches: presses.map(\.1), in: context)
    }
    // 按偏
    XCTAssertEqual(fix("tomorrp<w"), "tomorrow")
    // 有一下没按正，别的也跟着重新看；都按得很正就不动
    XCTAssertEqual(fix("yhe<"), "the")
    XCTAssertNil(fix("yhe"))
    XCTAssertEqual(fix("y<he"), "the")
    XCTAssertEqual(fix("wprk<", after: "I have to "), "work")
    XCTAssertEqual(fix("wp<rk", after: "I have to "), "work")
    // 打反、多打、少打、常见拼错
    for (typed, right) in ["teh": "the", "adn": "and", "waht": "what", "becuase": "because", "freind": "friend", "goverment": "government", "tommorow": "tomorrow", "Teh": "The"] {
      XCTAssertEqual(fix(typed), right, typed)
    }
    // 写法
    for (typed, right) in ["i": "I", "im": "I'm", "dont": "don't", "Dont": "Don't", "monday": "Monday"] { XCTAssertEqual(fix(typed), right, typed) }
    // 本来就对的、词表里没有的、特意大写的不动
    for text in ["the", "well", "were", "id", "ill", "its", "ok", "work>", "siliconflow", "pytorch", "yyds", "lol", "qwen", "USA", "iPhone", "GPT", "xcode"] {
      XCTAssertNil(fix(text), "\(text) → \(fix(text) ?? "")")
    }
    // 句子中间大写开头的多半是名字
    XCTAssertNil(fix("Teh", after: "I met "))
    // 网址、邮箱中间不动
    XCTAssertNil(fix("teh", after: "github."))
    XCTAssertNil(fix("teh", after: "a@"))
    XCTAssertEqual(fix("teh", after: "你好"), "the")
    // 自己打过两次的不改
    XCTAssertEqual(fix("li<on", after: "the "), nil)
    XCTAssertEqual(fix("brp<"), "bro")
    try "20000\tbrp\t2\n".write(to: folder.appendingPathComponent("en_habit.txt"), atomically: true, encoding: .utf8)
    XCTAssertNil(fix("brp<"))

    let start = Date()
    for _ in 0 ..< 20 { _ = fix("interna<tionalixation") }
    print("[KeyCorrection] 英文长词每次 \(Int(Date().timeIntervalSince(start) * 50)) 毫秒")
  }

  // MARK: 在真的输入法里走一遍

  func testInRime() async throws {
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
    let id = try XCTUnwrap(Rime.shared.getSchemas().map(\.schemaId).first { $0 == "rime_frost" })
    XCTAssertTrue(Rime.shared.setSchema(id))
    let context = RimeContext()
    context.currentSchema = RimeSchema(schemaId: id, schemaName: id)
    var before = ""
    context.calibrator.textBefore = { before }

    @discardableResult func type(_ text: String) -> TimeInterval {
      context.reset()
      context.resetCommitText()
      var slowest = 0.0
      for (letter, touch) in presses(text) {
        context.typos.note(touch)
        let start = Date()
        XCTAssertTrue(context.tryHandleInputText(String(letter)))
        slowest = max(slowest, Date().timeIntervalSince(start))
      }
      return slowest
    }
    var texts: [String] { context.suggestions.map(\.text) }

    // 关掉时什么都不多出来
    AssistantSettings.suggestsNeighborKeys = false
    type("nihs<o")
    let off = type("nihs<o"), plain = texts
    XCTAssertFalse(plain.prefix(3).contains("你好"))

    // 只提示，不自动用
    AssistantSettings.suggestsNeighborKeys = true
    AssistantSettings.autoCorrects = false
    type("nihs<o")
    XCTAssertEqual(texts.first, plain.first)
    XCTAssertEqual(texts.dropFirst().first, "你好")
    XCTAssertEqual(context.suggestions.first { $0.isAutocomplete }?.text, plain.first)

    // 自动用：排第一，原来的首选排第二，编码不变
    AssistantSettings.autoCorrects = true
    let on = type("nihs<o")
    print("[KeyCorrection] 单键最慢：关 \(Int(off * 1000)) 毫秒，开 \(Int(on * 1000)) 毫秒；候选 \(texts.prefix(4))")
    XCTAssertEqual(texts.prefix(2).map { $0 }, ["你好", plain[0]])
    XCTAssertEqual(context.suggestions.filter(\.isAutocomplete).map(\.text), ["你好"])
    XCTAssertEqual(context.getInputKeys(), "nihso")
    XCTAssertEqual(context.suggestions.filter { !$0.isCorrection }.map(\.text), plain)
    XCTAssertTrue(context.tryHandleInputCode(XK_space))
    XCTAssertEqual(context.commitText, "你好")

    // 紧接着按删除：还原，这次不再自动改；选了原样的以后也不改
    let undo = try XCTUnwrap(context.takeUndoable())
    XCTAssertEqual(undo.typed, "nihso")
    XCTAssertEqual(undo.inserted, "你好")
    XCTAssertNil(context.takeUndoable())
    context.resetCommitText()
    context.restore(undo.typed)
    XCTAssertEqual(context.getInputKeys(), "nihso")
    XCTAssertEqual(texts.first, plain.first)
    XCTAssertFalse(KeptInputs.contains("nihso"))
    XCTAssertTrue(context.tryHandleInputText(" "))
    XCTAssertFalse(context.commitText.isEmpty)
    XCTAssertTrue(KeptInputs.contains("nihso"))
    type("nihs<o")
    XCTAssertEqual(context.suggestions.first { $0.isAutocomplete }?.text, plain.first)

    // 标点也用改好的，还原时连标点一起
    type("womeb>")
    XCTAssertEqual(texts.first, "我们")
    XCTAssertTrue(context.tryHandleInputText(","))
    XCTAssertEqual(context.commitText, "我们，")
    XCTAssertEqual(context.takeUndoable()?.inserted, "我们，")
    // 中间又按了别的，就不能还原了
    type("womeb>")
    XCTAssertTrue(context.tryHandleInputText(" "))
    context.typos.note(press("h"))
    XCTAssertTrue(context.tryHandleInputText("h"))
    XCTAssertNil(context.takeUndoable())
    // 点了原来的首选，记住
    type("mingtu>an")
    XCTAssertEqual(texts.first, "明天")
    context.selectSuggestion(at: 1)
    if context.userInputKey.isEmpty { XCTAssertTrue(KeptInputs.contains("mingtuan")) }
    // 打对的、英文单词、简拼不受影响
    for text in ["ni>hao", "app>le", "iphone<", "nb>"] {
      type(text)
      XCTAssertNotEqual(context.suggestions.first?.isCorrection, true, text)
    }

    // 英文
    context.reset()
    context.asciiMode = true
    Rime.shared.asciiMode(true)
    before = "I will do it "
    type("tomorrp<w")
    XCTAssertEqual(texts.prefix(2).map { $0 }, ["tomorrpw", "tomorrow"])
    XCTAssertEqual(context.suggestions.filter(\.isAutocomplete).map(\.text), ["tomorrow"])
    XCTAssertTrue(context.tryHandleInputCode(XK_space))
    XCTAssertEqual(context.commitText, "tomorrow ")
    let word = try XCTUnwrap(context.takeUndoable())
    XCTAssertEqual(word.typed, "tomorrpw")
    context.resetCommitText()
    context.restore(word.typed)
    XCTAssertEqual(context.suggestions.first { $0.isAutocomplete }?.text, "tomorrpw")
    XCTAssertTrue(context.tryHandleInputText(" "))
    XCTAssertEqual(context.commitText, "tomorrpw ")
    XCTAssertTrue(KeptInputs.contains("en:tomorrpw"))
    type("tomorrp<w")
    XCTAssertEqual(context.suggestions.first { $0.isAutocomplete }?.text, "tomorrpw")

    type("teh")
    XCTAssertTrue(context.tryHandleInputText("."))
    XCTAssertEqual(context.commitText, "the.")
    type("dont")
    XCTAssertTrue(context.tryHandleInputText(" "))
    XCTAssertEqual(context.commitText, "don't ")
    // 点第二个和按空格一样；点第一个是原样
    type("adn")
    context.selectSuggestion(at: 1)
    XCTAssertEqual(context.commitText, "and")
    type("adn")
    context.selectSuggestion(at: 0)
    XCTAssertEqual(context.commitText, "adn")
    XCTAssertTrue(KeptInputs.contains("en:adn"))
    // 数字、网址符号跟在后面时照原样
    type("waht")
    XCTAssertTrue(context.tryHandleInputText("/"))
    XCTAssertEqual(context.commitText, "waht/")
    // 用户名那样的输入框不改
    context.allowsEnglishCorrection = { false }
    type("waht")
    XCTAssertTrue(context.tryHandleInputText(" "))
    XCTAssertEqual(context.commitText, "waht ")
  }
}
