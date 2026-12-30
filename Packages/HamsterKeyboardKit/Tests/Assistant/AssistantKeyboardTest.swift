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

  func testTranslationBuffer() {
    let host = FakeDocument("原有", cursor: 2)
    let buffer = TranslationBuffer()
    buffer.host = { host }
    var returns = 0
    buffer.onReturn = { returns += 1 }
    buffer.insertText("你😀好")
    buffer.adjustTextPosition(byCharacterOffset: -2)
    XCTAssertEqual(buffer.before, "你")
    buffer.adjustTextPosition(byCharacterOffset: 1)
    XCTAssertEqual(buffer.before, "你😀")
    buffer.deleteBackward()
    XCTAssertEqual(buffer.text, "你好")
    buffer.insertText("\n")
    XCTAssertEqual(returns, 1)
    XCTAssertEqual(buffer.text, "你好")
    XCTAssertEqual(host.text, "原有")
    // 翻译框空了，删除才轮到输入框
    buffer.deleteBackward(); buffer.adjustTextPosition(byCharacterOffset: 9); buffer.deleteBackward()
    XCTAssertEqual(host.text, "原有")
    buffer.deleteBackward()
    XCTAssertEqual(host.text, "原")
  }

  /// 真的输入框加上假的翻译，走一遍流程
  private func makeTranslator(_ text: String) -> (LiveTranslator, UITextViewDocument) {
    AssistantSettings.translateTarget = "auto"
    let host = UITextViewDocument(text)
    let translator = LiveTranslator()
    translator.host = { host }
    translator.delay = 0.05
    translator.translate = { text, _ in "<\(text)>" }
    return (translator, host)
  }

  private func wait(_ seconds: Double = 0.4) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

  func testLiveTranslate() async {
    let (translator, host) = makeTranslator("原有")
    translator.start()
    translator.buffer.insertText("你好")
    await wait()
    XCTAssertEqual(host.view.text, "原有<你好>")
    translator.buffer.insertText("吗")
    await wait()
    XCTAssertEqual(host.view.text, "原有<你好吗>", "译文要整段替换")
    // 回车：定下来，接着下一句
    translator.buffer.insertText("\n")
    XCTAssertNil(host.view.markedTextRange)
    XCTAssertTrue(translator.isActive)
    translator.buffer.insertText("好")
    // 还没译完就点完成，要等译文
    translator.finish()
    XCTAssertTrue(translator.isActive)
    await wait()
    XCTAssertFalse(translator.isActive)
    XCTAssertEqual(host.view.text, "原有<你好吗><好>")
    XCTAssertNil(host.view.markedTextRange)
  }

  /// 有时读不到输入框的内容，不能因此把一句话拆开
  func testLiveTranslateUnreadableHost() async {
    let (translator, host) = makeTranslator("原有")
    translator.start()
    translator.buffer.insertText("你好")
    await wait(0.6)
    host.isUnreadable = true
    translator.buffer.insertText("我们")
    await wait()
    XCTAssertEqual(host.view.text, "原有<你好我们>")
    translator.cancel()
    XCTAssertEqual(host.view.text, "原有")
  }

  func testLiveTranslateCancelAndSelection() async {
    let (translator, host) = makeTranslator("一二三")
    let view = host.view
    view.selectedRange = NSRange(location: 1, length: 1)
    translator.start()
    await wait()
    XCTAssertEqual(view.text, "一<二>三")
    translator.cancel()
    XCTAssertEqual(view.text, "一二三", "取消要放回选中的原文")
    // 删空翻译框，译文也跟着消失
    translator.start()
    translator.buffer.insertText("好")
    await wait()
    translator.buffer.deleteBackward()
    XCTAssertEqual(view.text, "一二三")
    translator.cancel()
  }

  /// 不改 translate 时，按设置里选的那一种翻译
  func testLiveTranslateFollowsEngine() async {
    let old = AssistantSettings.translateEngine
    defer { AssistantSettings.translateEngine = old }
    // 都还没准备好，正好看走的是哪一种
    for (engine, message) in [(TranslateEngine.claude, AssistantError.noKey), (.local, LocalTranslator.isSupported ? .noLocalPack : .noLocalSupport)] {
      AssistantSettings.translateEngine = engine
      let host = UITextViewDocument("")
      let translator = LiveTranslator()
      translator.host = { host }
      translator.start()
      translator.buffer.insertText("你好")
      translator.finish()
      for _ in 0 ..< 100 where translator.message == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
      XCTAssertEqual(translator.message, message.localizedDescription)
    }
  }

  func testLiveTranslateFailureAndMove() async {
    let (translator, host) = makeTranslator("")
    struct Offline: Error {}
    translator.translate = { _, _ in throw Offline() }
    translator.start()
    translator.buffer.insertText("你")
    translator.finish()
    await wait()
    XCTAssertTrue(translator.isActive, "没译成不能关掉，免得丢了原文")
    XCTAssertNotNil(translator.message)
    XCTAssertEqual(translator.buffer.text, "你")
    translator.translate = { text, _ in "<\(text)>" }
    translator.buffer.insertText("好")
    await wait()
    XCTAssertEqual(host.view.text, "<你好>")
    await wait() // 等它确认译文读得到
    // 点到开头：前面的译文算定下来，后面只译新打的
    host.view.unmarkText()
    host.view.selectedRange = NSRange(location: 0, length: 0)
    translator.buffer.insertText("吗")
    await wait()
    XCTAssertEqual(host.view.text, "<吗><你好>")
    // App 里点了发送，输入框清空，翻译框也清空
    host.view.text = ""
    translator.hostChanged()
    await wait()
    XCTAssertEqual(translator.buffer.text, "")
  }

  func testLiveStyle() throws {
    XCTAssertEqual(LiveStyle.url(for: "my-mac.local")?.absoluteString, "http://my-mac.local:47865/style.yaml")
    XCTAssertEqual(LiveStyle.url(for: "http://10.0.0.2:99/a.yaml")?.absoluteString, "http://10.0.0.2:99/a.yaml")
    XCTAssertNil(LiveStyle.url(for: "file:///etc/hosts"))
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let base = try HamsterConfigurationRepositories.shared.loadFromYAML(root.appendingPathComponent("Resources/SharedSupport/hamster.yaml"))
    let sample = try String(contentsOf: root.appendingPathComponent("scripts/style.yaml"), encoding: .utf8)
    // 示例文件写的就是自带的样子，叠上去不变
    XCTAssertEqual(LiveStyle.apply(sample, to: base), base)
    XCTAssertEqual(KeyboardStyle.current.translateHeight, 46)
    let changed = LiveStyle.apply("toolbar: {heightOfToolbar: 44}\nstyle: {translatePrompt: \"译成{target}：{text}\"}\nrime: {maximumNumberOfCandidateWords: 1}", to: base)
    XCTAssertEqual(changed?.toolbar?.heightOfToolbar, 44)
    XCTAssertEqual(changed?.toolbar?.candidateWordFontSize, base.toolbar?.candidateWordFontSize)
    XCTAssertEqual(changed?.rime, base.rime, "输入方案不能从网络上改")
    XCTAssertEqual(AssistantClient.translatePrompt("你好", to: .english), "译成英文：你好")
    XCTAssertEqual(LiveStyle.apply("toolbar: [", to: base), base)
    XCTAssertNil(AssistantClient.promptTemplate)
    XCTAssertEqual(KeyboardStyle.current, KeyboardStyle())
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

  /// 边说边出字：停顿时先识别，松手后没有新话就直接用，不再等
  func testStreamingSpeech() async throws {
    let saved = AssistantSettings.streamsSpeech
    defer { AssistantSettings.streamsSpeech = saved }
    let speech = Data((0 ..< 1600).flatMap { _ in [UInt8(0), UInt8(0x20)] }), silence = Data(count: 3200)
    func pause() async { try? await Task.sleep(nanoseconds: 60_000_000) }

    AssistantSettings.streamsSpeech = true
    let voice = VoiceInput()
    voice.tail = 0
    voice.liveRecognizer = { nil }
    var requests: [Int] = [], partials: [String] = [], result: String?
    voice.transcribe = { requests.append($0.count); return "第\(requests.count)次" }
    voice.onPartial = { partials.append($0) }
    voice.onText = { result = $0 }
    voice.beginForTesting()
    for _ in 0 ..< 10 { voice.append(speech); await pause() }
    XCTAssertEqual(partials, ["第1次"])
    for _ in 0 ..< 4 { voice.append(silence); await pause() }
    XCTAssertEqual(partials.last, "第2次")
    voice.finish()
    XCTAssertEqual(result, "第2次")
    XCTAssertEqual(requests.count, 2)
    XCTAssertEqual(voice.state, .idle)

    // 松手前还在说：最后整段再识别一次
    result = nil
    voice.beginForTesting()
    for _ in 0 ..< 10 { voice.append(speech); await pause() }
    for _ in 0 ..< 3 { voice.append(speech) }
    voice.finish()
    XCTAssertEqual(voice.state, .recognizing)
    await pause()
    XCTAssertEqual(result, "第4次")
    XCTAssertEqual(requests.last, 13 * 3200)

    // 取消时撤掉已经显示的
    voice.beginForTesting()
    for _ in 0 ..< 10 { voice.append(speech); await pause() }
    voice.cancel()
    XCTAssertEqual(partials.last, "")

    // 关掉后只在松手时识别
    AssistantSettings.streamsSpeech = false
    let before = requests.count
    voice.beginForTesting()
    for _ in 0 ..< 10 { voice.append(speech); await pause() }
    XCTAssertEqual(requests.count, before)
    voice.finish()
    await pause()
    XCTAssertEqual(requests.count, before + 1)
  }

  func testVoiceLevel() {
    XCTAssertEqual(VoiceInput.level(of: Data(count: 3200)), 0)
    let loud = Data((0 ..< 1600).flatMap { _ in [UInt8(0xFF), UInt8(0x3F)] })
    XCTAssertGreaterThan(VoiceInput.level(of: loud), 0.9)
  }
}

/// 用真的 UITextView 当 App 的输入框
private final class UITextViewDocument: NSObject, UITextDocumentProxy {
  let view = UITextView()
  var isUnreadable = false
  init(_ text: String) {
    super.init()
    view.text = text
    view.selectedRange = NSRange(location: text.utf16.count, length: 0)
  }

  let documentIdentifier = UUID()
  var documentInputMode: UITextInputMode?
  var hasText: Bool { view.hasText }
  var selectedText: String? { view.selectedRange.length == 0 ? nil : (view.text as NSString).substring(with: view.selectedRange) }
  var documentContextBeforeInput: String? { isUnreadable ? nil : (view.text as NSString).substring(to: view.selectedRange.location) }
  var documentContextAfterInput: String? { isUnreadable ? nil : (view.text as NSString).substring(from: view.selectedRange.location) }
  func adjustTextPosition(byCharacterOffset offset: Int) { view.selectedRange.location += offset }
  func setMarkedText(_ text: String, selectedRange: NSRange) { view.setMarkedText(text, selectedRange: selectedRange) }
  func unmarkText() { view.unmarkText() }
  func insertText(_ text: String) { view.insertText(text) }
  func deleteBackward() { view.deleteBackward() }
}
