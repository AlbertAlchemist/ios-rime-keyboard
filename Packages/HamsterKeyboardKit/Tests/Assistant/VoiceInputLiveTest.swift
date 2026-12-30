@testable import HamsterKeyboardKit
import HamsterKit
import UIKit
import XCTest

/// 苹果本地识别的流程。识别器是假的：收到第几段就报第几段
@MainActor
final class VoiceInputLiveTest: XCTestCase {
  private struct Broken: LocalizedError { var errorDescription: String? { "坏了" } }

  private let chunk = Data(count: 3200)
  private var voice: VoiceInput!
  private var partials: [String] = []
  private var result: String?
  private var uploads: [Int] = []
  private var isCancelled = false

  override func setUp() async throws {
    voice = VoiceInput()
    partials = []
    result = nil
    uploads = []
    isCancelled = false
    voice.onPartial = { [unowned self] in partials.append($0) }
    voice.onText = { [unowned self] in result = $0 }
    voice.transcribe = { [unowned self] in uploads.append($0.count); return "云端" }
    voice.hasKey = { true }
    voice.finishesInCloud = { false }
    voice.tail = 0
  }

  /// failAt：收到第几段时出错；final：松手后给的全文，nil 表示一直不给，空串表示没听到
  private func use(failAt: Int? = nil, final: String? = "全文") {
    voice.liveRecognizer = { [unowned self] in
      { audio, onPartial in
        var count = 0
        for await _ in audio {
          count += 1
          if count == failAt { throw Broken() }
          if final != "" { await onPartial("第\(count)段") }
        }
        do { if final == nil || Task.isCancelled { try await Task.sleep(nanoseconds: 60_000_000_000) } } catch { self.isCancelled = true; throw error }
        return final ?? ""
      }
    }
  }

  private func pause() async { try? await Task.sleep(nanoseconds: 300_000_000) }

  private func speak(_ count: Int) async {
    for _ in 0 ..< count { voice.append(chunk) }
    await pause()
  }

  func testPartialsThenFinal() async {
    use()
    voice.beginForTesting()
    await speak(4)
    XCTAssertEqual(partials, ["第1段", "第2段", "第3段", "第4段"])
    voice.finish()
    XCTAssertEqual(voice.state, .recognizing)
    await pause()
    XCTAssertEqual(result, "全文")
    XCTAssertEqual(voice.state, .idle)
    XCTAssertEqual(uploads, [])
    XCTAssertTrue(AssistantSettings.speechTiming.hasSuffix("（苹果本地）"))
  }

  func testNothingHeard() async {
    use(final: "")
    voice.beginForTesting()
    voice.append(Data(count: 16000))
    voice.finish()
    await pause()
    XCTAssertNil(result)
    XCTAssertEqual(voice.state, .failed("没听到说话", needsApp: false))
    XCTAssertEqual(uploads, [])
  }

  /// 麦克风还没打开就松手
  func testReleaseBeforeStart() async {
    use(final: nil)
    voice.attach(to: UIView())
    voice.start(holding: true)
    XCTAssertEqual(voice.state, .opening)
    voice.finish()
    XCTAssertEqual(voice.state, .idle)
    await pause()
    XCTAssertTrue(isCancelled)
    XCTAssertEqual(partials, [])
    XCTAssertNil(result)
    voice.close()
  }

  func testCancel() async {
    use(final: nil)
    voice.beginForTesting()
    await speak(4)
    voice.cancel()
    XCTAssertEqual(partials.last, "")
    await pause()
    XCTAssertTrue(isCancelled)
    XCTAssertEqual(partials.count, 5)

    // 松手后等结果时也能取消
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    voice.cancel()
    await pause()
    XCTAssertNil(result)
    XCTAssertEqual(uploads, [])
    XCTAssertEqual(voice.state, .idle)
  }

  /// 中途出错：接着录，松手后整段交给硅基流动
  func testFallsBackToCloud() async {
    use(failAt: 3)
    voice.beginForTesting()
    await speak(4)
    XCTAssertEqual(voice.state, .listening)
    await speak(4)
    voice.finish()
    await pause()
    XCTAssertEqual(uploads, [8 * 3200])
    XCTAssertEqual(result, "云端")
    XCTAssertTrue(AssistantSettings.speechTiming.contains("坏了"))
  }

  /// 出错时已经松手
  func testFallsBackAfterRelease() async {
    use(failAt: 4)
    voice.beginForTesting()
    for _ in 0 ..< 4 { voice.append(chunk) }
    voice.finish()
    await pause()
    XCTAssertEqual(uploads, [4 * 3200])
    XCTAssertEqual(result, "云端")
  }

  /// 没有 Key：留下已经认出来的；什么都没认出来就说明原因
  func testFailsWithoutKey() async {
    voice.hasKey = { false }
    use(failAt: 3)
    voice.beginForTesting()
    await speak(4)
    XCTAssertEqual(result, "第2段")
    XCTAssertEqual(voice.state, .idle)

    use(failAt: 1)
    voice.beginForTesting()
    await speak(1)
    XCTAssertEqual(voice.state, .failed("坏了", needsApp: true))
    XCTAssertEqual(uploads, [])
  }

  /// 苹果出字，松手后换成硅基流动的
  func testCloudFinishes() async {
    voice.finishesInCloud = { true }
    use()
    voice.beginForTesting()
    await speak(4)
    XCTAssertEqual(partials.last, "第4段")
    XCTAssertEqual(uploads, [], "说话时不发录音")
    voice.finish()
    await pause()
    XCTAssertEqual(uploads, [4 * 3200])
    XCTAssertEqual(result, "云端")
    XCTAssertEqual(voice.state, .idle)
    XCTAssertTrue(AssistantSettings.speechTiming.contains("硅基流动定稿"))
  }

  /// 没网、太慢、只听到标点、没有 Key：都留下苹果的
  func testKeepsAppleWithoutCloud() async {
    voice.finishesInCloud = { true }
    voice.cloudWait = { _ in 0.05 }
    let answers: [(Data) async throws -> String] = [
      { _ in throw Broken() },
      { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "云端" },
      { _ in "。" },
    ]
    for (answer, note) in zip(answers, ["坏了", "太慢", "没听到说话"]) {
      result = nil
      voice.transcribe = answer
      use()
      voice.beginForTesting()
      await speak(4)
      voice.finish()
      await pause()
      await pause()
      XCTAssertEqual(result, "全文", note)
      XCTAssertEqual(voice.state, .idle)
      XCTAssertTrue(AssistantSettings.speechTiming.contains(note), AssistantSettings.speechTiming)
    }

    voice.hasKey = { false }
    voice.transcribe = { [unowned self] in uploads.append($0.count); return "云端" }
    result = nil
    use()
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    await pause()
    XCTAssertEqual(result, "全文")
    XCTAssertEqual(uploads, [])
  }

  /// 苹果什么都没认出来：多等一会儿硅基流动。两边都没有才说没听到
  func testCloudWhenAppleHearsNothing() async {
    voice.finishesInCloud = { true }
    voice.cloudWait = { _ in 0.02 }
    voice.transcribe = { _ in try await Task.sleep(nanoseconds: 60_000_000); return "云端" }
    use(final: "")
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    await pause()
    await pause()
    XCTAssertEqual(result, "云端")

    result = nil
    voice.transcribe = { _ in throw AssistantError.empty }
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    await pause()
    XCTAssertNil(result)
    XCTAssertEqual(voice.state, .failed("没听到说话", needsApp: false))
  }

  /// 等定稿时取消：不上屏，请求也停掉
  func testCancelWhileCloudFinishes() async {
    var stopped = false
    voice.finishesInCloud = { true }
    voice.transcribe = { _ in
      do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { stopped = true; throw error }
      return "云端"
    }
    use()
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    await pause()
    XCTAssertEqual(voice.state, .recognizing)
    voice.cancel()
    await pause()
    XCTAssertTrue(stopped)
    XCTAssertNil(result)
    XCTAssertEqual(partials.last, "")
    XCTAssertEqual(voice.state, .idle)
  }

  /// 等硅基流动时接着打字：马上用当时的字，请求停掉
  func testConfirmSkipsCloud() async {
    var stopped = false
    voice.finishesInCloud = { true }
    voice.transcribe = { _ in
      do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { stopped = true; throw error }
      return "云端"
    }
    use()
    voice.beginForTesting()
    XCTAssertFalse(voice.canConfirm)
    await speak(4)
    voice.confirm()
    XCTAssertEqual(voice.state, .listening, "还在说，不算")
    voice.finish()
    await pause()
    XCTAssertEqual(voice.state, .recognizing)
    XCTAssertTrue(voice.canConfirm)
    voice.confirm()
    XCTAssertEqual(result, "第4段")
    await pause()
    XCTAssertTrue(stopped)
    XCTAssertEqual(voice.state, .idle)
    XCTAssertFalse(voice.canConfirm)
    XCTAssertTrue(AssistantSettings.speechTiming.contains("没等硅基流动"))
  }

  /// 说完面板就收起；按别的键就用当时的字
  func testPanelClosesAndKeyConfirms() async throws {
    voice.finishesInCloud = { true }
    voice.transcribe = { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "云端" }
    use()
    let context = KeyboardContext()
    let panel = VoicePanelView(context: context, voice: voice, openApp: {})
    panel.frame = CGRect(x: 0, y: 0, width: 393, height: 230)
    context.toolPanel = .voice
    voice.beginForTesting()
    await speak(4)
    voice.willCancel = true
    await pause()
    voice.willCancel = false
    panel.circle.sendActions(for: .touchUpInside)
    XCTAssertEqual(voice.state, .recognizing)
    await pause()
    XCTAssertNil(context.toolPanel)
    XCTAssertNil(result)
    voice.confirm()
    XCTAssertEqual(result, "第4段")
    XCTAssertEqual(voice.state, .idle)
  }

  /// 还没有字：面板留着等；没听到再点一下重说
  func testPanelWaitsWithoutText() async {
    voice.liveRecognizer = { nil }
    voice.transcribe = { _ in try await Task.sleep(nanoseconds: 600_000_000); throw AssistantError.empty }
    let context = KeyboardContext()
    let panel = VoicePanelView(context: context, voice: voice, openApp: {})
    panel.frame = CGRect(x: 0, y: 0, width: 393, height: 230)
    context.toolPanel = .voice
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    await pause()
    XCTAssertEqual(context.toolPanel, .voice)
    await pause()
    await pause()
    XCTAssertEqual(voice.state, .failed("没听到说话", needsApp: false))
  }

  /// 点了输入框或已经发出去：不再动输入框；自己刚写字引起的变化不算
  func testHostChanged() async {
    var left = 0
    voice.onLeave = { left += 1 }
    voice.finishesInCloud = { true }
    voice.transcribe = { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "云端" }
    use()
    voice.beginForTesting()
    await speak(4)
    voice.hostChanged()
    XCTAssertEqual(voice.state, .listening)
    for _ in 0 ..< 2 { voice.append(chunk) }
    try? await Task.sleep(nanoseconds: 50_000_000)
    voice.finish()
    voice.hostChanged()
    XCTAssertEqual(voice.state, .recognizing)
    await pause()
    await pause()
    voice.hostChanged()
    XCTAssertEqual(voice.state, .idle)
    XCTAssertEqual(left, 1)
    XCTAssertNil(result)
    XCTAssertNotEqual(partials.last, "")
  }

  /// 键盘收起：字留下
  func testCloseKeepsText() async {
    voice.finishesInCloud = { true }
    voice.transcribe = { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "云端" }
    use()
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    voice.close()
    XCTAssertEqual(result, "第4段")
    XCTAssertNotEqual(partials.last, "")
  }

  /// 松手后还收最后一点声音；这时就接着打字，录音根本不发出去
  func testTail() async {
    voice.finishesInCloud = { true }
    voice.tail = 0.1
    use()
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    XCTAssertEqual(voice.state, .recognizing)
    voice.append(chunk)
    try? await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertEqual(uploads, [5 * 3200])
    XCTAssertEqual(result, "云端")

    uploads = []
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    voice.confirm()
    try? await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertEqual(result, "第4段")
    XCTAssertEqual(uploads, [])

    result = nil
    voice.beginForTesting()
    await speak(4)
    voice.finish()
    voice.cancel()
    try? await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertNil(result)
    XCTAssertEqual(voice.state, .idle)
  }

  /// 长按还没算数时先开麦：算数后，前面录到的不丢；不算数就全部丢掉
  func testPrepare() async {
    voice.finishesInCloud = { true }
    use()
    voice.attach(to: UIView())
    voice.prepare()
    voice.opened()
    voice.append(chunk)
    voice.append(chunk)
    XCTAssertEqual(voice.state, .idle)
    voice.start(holding: true)
    XCTAssertEqual(voice.state, .listening)
    voice.append(chunk)
    voice.append(chunk)
    voice.finish()
    await pause()
    XCTAssertEqual(uploads, [4 * 3200])
    XCTAssertEqual(result, "云端")

    // 只是点了一下空格
    voice.prepare()
    voice.opened()
    voice.append(chunk)
    voice.stopPreparing()
    voice.append(chunk)
    XCTAssertEqual(voice.state, .idle)
    // 长按算数时麦克风还没开好
    var ready = 0
    voice.onReady = { ready += 1 }
    voice.prepare()
    voice.start(holding: true)
    XCTAssertEqual(voice.state, .opening)
    XCTAssertEqual(ready, 0)
    voice.opened()
    XCTAssertEqual(ready, 1)
    XCTAssertEqual(voice.state, .listening)
    voice.close()
    XCTAssertEqual(voice.state, .idle)
  }

  /// 等麦克风时是淡蓝色、小一圈，开好了长到位；不出现灰色
  func testPanelGrows() async {
    let context = KeyboardContext()
    let panel = VoicePanelView(context: context, voice: voice) {}
    func look() async -> (color: UIColor?, scale: CGFloat) {
      try? await Task.sleep(nanoseconds: 50_000_000)
      return (panel.circle.backgroundColor, panel.circle.transform.a)
    }
    for state in [VoiceInput.State.idle, .opening] {
      voice.preview(state)
      let now = await look()
      XCTAssertEqual(now.color, .systemBlue.withAlphaComponent(0.4))
      XCTAssertEqual(now.scale, 0.8, accuracy: 0.01)
    }
    voice.preview(.listening)
    let heard = await look()
    XCTAssertEqual(heard.color, .systemBlue)
    XCTAssertEqual(heard.scale, 1, accuracy: 0.01)
    voice.preview(.failed(VoiceInput.unheard, needsApp: false))
    let failed = await look()
    XCTAssertEqual(failed.color, .systemGray)
    voice.preview(.idle)
  }

  /// 停下来以后按空格，开麦和算数都更早；正在打字时照旧
  func testHoldTimes() {
    voice.isQuiet = { _ in true }
    XCTAssertEqual(voice.holdTimes(usual: 0.5).prepare, 0.1)
    XCTAssertEqual(voice.holdTimes(usual: 0.5).talk, 0.3)
    XCTAssertEqual(voice.holdTimes(usual: 0.25).talk, 0.25)
    voice.isQuiet = { _ in false }
    XCTAssertEqual(voice.holdTimes(usual: 0.5).prepare, 0.2)
    XCTAssertEqual(voice.holdTimes(usual: 0.5).talk, 0.5)
    voice.isQuiet = { _ in true }
  }

  /// 提前装好录音的网页要多久、占多少，记在日志里
  func testWarmUpIsQuick() async {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    var times: [Double] = []
    for _ in 0 ..< 3 {
      let microphone = KeyboardMicrophone(host: window), start = Date()
      microphone.warmUp()
      times.append(Date().timeIntervalSince(start) * 1000)
      try? await Task.sleep(nanoseconds: 600_000_000)
      microphone.close()
    }
    print("[WarmUp] \(times.map { Int($0) }) 毫秒")
    XCTAssertLessThan(times.last ?? 0, 100)
  }

  func testEngineChoice() async {
    let saved = SpeechSettings.engine
    defer { SpeechSettings.engine = saved }
    UserDefaults.hamster.removeObject(forKey: "speech.engine")
    XCTAssertEqual(SpeechSettings.engine, .both)
    XCTAssertTrue(VoiceInput().finishesInCloud())
    XCTAssertEqual(voice.liveRecognizer() != nil, AppleSpeech.isSupported)
    SpeechSettings.engine = .apple
    XCTAssertFalse(VoiceInput().finishesInCloud())
    XCTAssertEqual(voice.liveRecognizer() != nil, AppleSpeech.isSupported)
    SpeechSettings.engine = .siliconflow
    XCTAssertNil(voice.liveRecognizer())

    // 用硅基流动时没有 Key 就不开始；苹果本地不需要 Key
    voice.hasKey = { false }
    voice.attach(to: UIView())
    voice.start(holding: false)
    XCTAssertEqual(voice.state, .failed(AssistantError.noKey.localizedDescription, needsApp: true))
    use()
    voice.start(holding: false)
    XCTAssertEqual(voice.state, .opening)
    voice.close()
  }

  /// 模拟器跑不了真的识别器（有时系统还谎称模型已装好）：要马上报错，好换硅基流动
  func testRealRecognizerWithoutModel() async {
    let (audio, feed) = AsyncStream<Data>.makeStream()
    feed.yield(chunk)
    do {
      _ = try await AppleSpeech.recognize(audio, language: .chinese) { _ in }
      XCTFail("没有模型却没报错")
    } catch {}
  }
}
