@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import XCTest
import ZIPFoundation

/// 停顿时用 Apple 智能校准首选。模型用假的，只看流程
@MainActor
final class AppleCalibratorTest: XCTestCase {
  private let suite = "AppleCalibratorTest"
  private var saved = false

  override func setUp() async throws {
    saved = AssistantSettings.usesAppleJudge
    AssistantSettings.usesAppleJudge = true
    let store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    AppleCalibrator.defaults = store
    PinnedCandidates.defaults = store
  }

  override func tearDown() async throws {
    AssistantSettings.usesAppleJudge = saved
    UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
    AppleCalibrator.defaults = .hamster
    PinnedCandidates.defaults = .hamster
  }

  func testOptions() {
    XCTAssertEqual(AppleJudge.options(first: "他说他累了", others: ["他说", "她说他累了"]), ["他说他累了", "她说她累了", "它说它累了"])
    XCTAssertEqual(AppleJudge.options(first: "事实", others: ["实时", "实施", "是", "时事", "史诗", "失实"]), ["事实", "实时", "实施", "时事", "史诗"])
    XCTAssertEqual(AppleJudge.options(first: "出发", others: ["吃饭", "充分", "采访", "成分", "处罚", "财富", "吃", "超凡", "存放", "厨房"], isFull: false).count, 9)
    XCTAssertEqual(AppleJudge.options(first: "今天天气不错", others: ["今天"]), ["今天天气不错"])
    // 整句：最多三个，人称在前，后面是换了同音词的；夹着英文和表情的不要
    XCTAssertEqual(AppleJudge.options(first: "今天的公式很多", others: ["今天的公式很😀"], homophones: ["今天的公事很多", "今天的攻势很多", "今天的宫室很多"]), ["今天的公式很多", "今天的公事很多", "今天的攻势很多"])
    XCTAssertEqual(AppleJudge.options(first: "他说他累了", others: [], homophones: ["他睡他累了"]), ["他说他累了", "她说她累了", "它说它累了"])
    XCTAssertEqual(AppleJudge.words(in: "今天的公式很多").map(\.count).reduce(0, +), 7)
    XCTAssertTrue(AppleJudge.isRefusal("guardrailViolation(May contain unsafe content)"))
    XCTAssertFalse(AppleJudge.isRefusal("rateLimited"))
    XCTAssertTrue(AppleJudge.onlyPersonDiffers("他来了", "她来了"))
    XCTAssertFalse(AppleJudge.onlyPersonDiffers("事实", "实时"))
    XCTAssertEqual(AppleJudge.context("你好。\n我姐姐到了ta shuo", typing: "ta shuo"), "你好。 我姐姐到了")
  }

  func testWordFrequency() {
    let common = WordFrequency.of("公式") ?? 0, rare = WordFrequency.of("共识") ?? 0
    XCTAssertEqual(common, 4.2, accuracy: 0.05)
    XCTAssertGreaterThan(common, rare)
    XCTAssertNotNil(WordFrequency.of("办公室"))
    for word in ["周墨", "公", "今天天气", "abc", ""] { XCTAssertNil(WordFrequency.of(word), word) }
  }

  func testPlace() {
    func place(_ answer: String, _ list: [String], _ used: [String: Int] = [:], row: Int = 5, isFull: Bool = true) -> Int {
      AppleCalibrator.place(of: answer, in: list, used: used, row: row, isFull: isFull)
    }
    // 差不多一样常用的、只差人称的、整句，直接排第一
    XCTAssertEqual(place("同意", ["统一", "同一", "同意"]), 0)
    XCTAssertEqual(place("她说", ["他说", "踏说"]), 0)
    XCTAssertEqual(place("今天的公事很多", ["今天的公式很多"]), 0)
    // 少见得多的、不是词的，不动首选，放第二
    XCTAssertEqual(place("共识", ["公式", "公事", "攻势", "共识"]), 1)
    XCTAssertEqual(place("周墨", ["周末", "周墨"]), 1)
    // 自己常用的在前面，挑中的跟在后面；常用的占满一行时，放在这一行最后
    let cf = ["出发", "吃饭", "充分", "采访", "成分", "处罚", "财富", "超凡"]
    XCTAssertEqual(place("超凡", cf, ["出发": 5, "吃饭": 4], isFull: false), 2)
    XCTAssertEqual(place("超凡", cf, ["出发": 5, "采访": 2], isFull: false), 4)
    let busy = ["出发": 5, "吃饭": 9, "充分": 3, "采访": 4, "成分": 3, "处罚": 3]
    XCTAssertEqual(place("超凡", cf, busy, isFull: false), 4)
    XCTAssertEqual(place("超凡", cf, busy, row: 6, isFull: false), 5)
    // 自己用过但用得不多的，越过用得更少的
    XCTAssertEqual(place("财富", cf, ["出发": 5, "吃饭": 4, "充分": 1, "财富": 2], isFull: false), 2)
    // 不会比原来还靠后，也不会超出这一行
    XCTAssertEqual(place("吃饭", cf, ["出发": 5, "充分": 3, "采访": 3], isFull: false), 1)
    XCTAssertEqual(place("超凡", cf, busy, row: 1, isFull: false), 1)
    // 自己用过几次比平常有多常用要紧
    XCTAssertEqual(place("同意", ["统一", "同意"], ["统一": 4]), 1)
    XCTAssertEqual(place("共识", ["公式", "共识"], ["公式": 4, "共识": 2]), 0)
    XCTAssertEqual(place("共识", ["公式", "共识"], ["公式": 9, "共识": 2]), 1)
    XCTAssertTrue(AppleCalibrator.isFull("shi shi"))
    XCTAssertFalse(AppleCalibrator.isFull("c f"))
    XCTAssertFalse(AppleCalibrator.isFull("sh shi"))
  }

  func testFlow() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "先运行 make schema")
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("Apple-\(UUID().uuidString)")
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

    var asked: [(String, [String])] = [], answer: (String, [String]) -> String? = { _, _ in nil }, allowed = true
    let judge = rime.calibrator
    judge.pause = 20_000_000
    judge.grace = 0
    judge.isReady = { true }
    judge.canReorder = { allowed }
    judge.textBefore = { "我姐姐到了" }
    judge.choose = { context, options in
      await MainActor.run { asked.append((context, options)); return answer(context, options) }
    }
    func type(_ keys: String, wait: Bool = true) async throws {
      rime.reset()
      rime.resetCommitText()
      asked = []
      for key in keys { XCTAssertTrue(rime.tryHandleInputText(String(key))) }
      if wait { try await Task.sleep(nanoseconds: 150_000_000) }
    }

    // 停下来只问一次，挑中的排第一，空格上屏的就是它
    answer = { _, options in options.first { $0.hasPrefix("她") } }
    try await type("tashuotaleile")
    XCTAssertEqual(asked.count, 1)
    XCTAssertEqual(asked.first?.0, "我姐姐到了")
    XCTAssertEqual(rime.suggestions.first?.text.first, "她")
    XCTAssertEqual(rime.suggestions.filter(\.isAutocomplete).count, 1)
    let text = try XCTUnwrap(rime.suggestions.first?.text)
    XCTAssertTrue(rime.tryHandleInputCode(XK_space))
    XCTAssertEqual(rime.commitText, text)
    XCTAssertTrue(rime.userInputKey.isEmpty)

    // 正在点候选时不换；没停下来的不问
    allowed = false
    try await type("tashuotaleile")
    XCTAssertEqual(rime.suggestions.first?.text.first, "他")
    allowed = true
    try await type("tashuo", wait: false)
    XCTAssertTrue(rime.tryHandleInputCode(XK_BackSpace))
    rime.reset()
    try await Task.sleep(nanoseconds: 100_000_000)
    XCTAssertTrue(asked.isEmpty)

    // 同音词：没把握的放第二，首选不动；仍按引擎的编号选
    try await type("shishi")
    let words = rime.suggestions.map(\.text)
    XCTAssertGreaterThan(asked.first?.1.count ?? 0, 2, "\(words.prefix(5))")
    let wanted = try XCTUnwrap(asked.first?.1.last), number = try XCTUnwrap(words.firstIndex(of: wanted))
    XCTAssertGreaterThan(number, 1)
    XCTAssertFalse(AppleCalibrator.isSure(wanted, over: words[0], used: [:], isFull: true), wanted)
    answer = { _, options in options.contains(wanted) ? wanted : nil }
    try await type("shishi")
    XCTAssertEqual(rime.suggestions.prefix(2).map(\.text), [words[0], wanted])
    XCTAssertEqual(rime.suggestions.prefix(2).map(\.isAutocomplete), [true, false])
    XCTAssertEqual(rime.suggestions[1].index, number)
    XCTAssertTrue(rime.tryHandleInputCode(XK_space))
    XCTAssertEqual(rime.commitText, words[0])

    // 自己选过它，跟首选差不多多，下次就排第一
    try await type("shishi")
    rime.selectSuggestion(at: 1)
    XCTAssertEqual(rime.commitText, wanted)
    XCTAssertEqual(AppleCalibrator.used[wanted], 2)
    try await type("shishi")
    XCTAssertEqual(rime.suggestions.first?.text, wanted)
    XCTAssertEqual(rime.suggestions.first?.index, Rime.shared.candidateListWithIndex(index: 0, andCount: 50).firstIndex { $0.text == wanted })

    // 一直只用一个写法的短词也问，但首选还是自己用的
    answer = { _, options in options.last }
    for _ in 0 ..< 3 {
      try await type("gongshi")
      XCTAssertEqual(asked.count, 1)
      let own = try XCTUnwrap(rime.suggestions.firstIndex { $0.text == "公式" })
      rime.selectSuggestion(at: own)
    }
    try await type("gongshi")
    XCTAssertEqual(asked.count, 1)
    XCTAssertEqual(rime.suggestions.first?.text, "公式")
    XCTAssertNotNil(rime.suggestions[1].additionalInfo[AppleCalibrator.mark])
    // 刚放上去就点，按原来看到的位置选
    judge.grace = 5
    try await type("gongshi")
    let shown = try XCTUnwrap(rime.suggestions.dropFirst(2).first?.text)
    judge.undoIfTooSoon()
    XCTAssertEqual(rime.suggestions[1].text, shown)
    XCTAssertNil(rime.suggestions[1].additionalInfo[AppleCalibrator.mark])
    judge.grace = 0

    // 简拼：排在自己选过的后面，不出第一行
    judge.row = { 4 }
    answer = { _, options in options.last }
    try await type("cf")
    let short = rime.suggestions.map(\.text), last = try XCTUnwrap(asked.first?.1.last)
    XCTAssertEqual(short.first, asked.first?.1.first)
    XCTAssertEqual(short[1], last)
    for word in short.filter({ $0 != last && $0.count == 2 }).prefix(3) {
      try await type("cf", wait: false)
      rime.selectSuggestion(at: try XCTUnwrap(rime.suggestions.firstIndex { $0.text == word }))
      XCTAssertEqual(rime.commitText, word)
    }
    try await type("cf")
    if asked.first?.1.last == last { XCTAssertEqual(rime.suggestions.firstIndex { $0.text == last }, 3) }
    judge.row = { 5 }

    answer = { _, _ in nil }
    // 他、她、它除外
    for _ in 0 ..< 3 { try await type("tashuo"); XCTAssertTrue(rime.tryHandleInputCode(XK_space)) }
    try await type("tashuo")
    XCTAssertEqual(asked.first?.1, ["他说", "她说", "它说"])

    // 刚换上就按空格，上屏的是原来看到的；过一会儿再按才是新的
    answer = { _, options in options.first { $0.hasPrefix("她") } }
    for (grace, expected) in [(5.0, "他说"), (0.05, "她说")] {
      judge.grace = grace
      try await type("tashuo")
      XCTAssertEqual(rime.suggestions.first?.text, "她说")
      XCTAssertTrue(rime.tryHandleInputCode(XK_space))
      XCTAssertEqual(rime.commitText, expected)
    }
    judge.grace = 5
    try await type("tashuo")
    rime.selectSuggestion(at: 0)
    XCTAssertEqual(rime.commitText, "他说")
    judge.grace = 0

    // 手动固定过的不问；关掉开关也不问
    PinnedCandidates["shishi"] = [words[2]: 0]
    try await type("shishi")
    XCTAssertTrue(asked.isEmpty)
    PinnedCandidates["shishi"] = [:]
    AssistantSettings.usesAppleJudge = false
    try await type("shishi")
    XCTAssertTrue(asked.isEmpty)
    AssistantSettings.usesAppleJudge = true

    // 整句：换同音词来问；借用过引擎以后，正在打的不能变
    answer = { _, options in options.last }
    try await type("jintiandegongshihenduo")
    XCTAssertEqual(asked.count, 1)
    XCTAssertEqual(asked.first?.1.count, 3, "\(asked)")
    XCTAssertEqual(rime.getInputKeys(), "jintiandegongshihenduo")
    let sentence = try XCTUnwrap(asked.first?.1.last)
    XCTAssertEqual(rime.suggestions.first?.text, sentence)
    XCTAssertTrue(rime.tryHandleInputCode(XK_space))
    XCTAssertEqual(rime.commitText, sentence)

    // 系统误以为内容不合适：只跳过这一句，下一句照问
    judge.choose = { _, _ in throw NSError(domain: "guardrailViolation", code: 1) }
    try await type("shishi")
    XCTAssertTrue(AssistantSettings.appleJudgeNote.contains("没有回答"))

    // 出错以后歇一会儿，打字照常
    judge.choose = { _, _ in throw CancellationError() }
    try await type("shishi")
    XCTAssertFalse(rime.suggestions.isEmpty)
    XCTAssertTrue(AssistantSettings.appleJudgeNote.contains("没有成功"))
  }
}
