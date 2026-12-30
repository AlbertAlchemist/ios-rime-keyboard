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

    // 同音词：挑引擎里有的，仍按引擎的编号选
    try await type("shishi")
    let words = rime.suggestions.map(\.text)
    XCTAssertGreaterThan(asked.first?.1.count ?? 0, 2, "\(words.prefix(5))")
    let wanted = words[1]
    answer = { _, _ in wanted }
    try await type("shishi")
    XCTAssertEqual(rime.suggestions.first?.text, wanted)
    XCTAssertEqual(rime.suggestions.first?.index, 1)

    // 自己改选过，以后听自己的
    let mine = try XCTUnwrap(rime.suggestions.firstIndex { $0.text == words[0] })
    rime.selectSuggestion(at: mine)
    XCTAssertEqual(rime.commitText, words[0])
    XCTAssertTrue(AppleCalibrator.isSettled(words[0], for: "shishi"))
    try await type("shishi")
    XCTAssertTrue(asked.isEmpty)
    XCTAssertEqual(rime.suggestions.first?.text, words[0])

    // 两种写法都用过，记忆分不出来，才问
    rime.selectSuggestion(at: 2)
    try await type("shishi")
    XCTAssertEqual(asked.count, 1)

    // 只按空格上屏的也算记忆：同一个写法用两次以后不问
    answer = { _, _ in nil }
    for _ in 0 ..< 2 {
      try await type("gongshi")
      XCTAssertEqual(asked.count, 1)
      XCTAssertTrue(rime.tryHandleInputCode(XK_space))
    }
    try await type("gongshi")
    XCTAssertTrue(asked.isEmpty)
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
