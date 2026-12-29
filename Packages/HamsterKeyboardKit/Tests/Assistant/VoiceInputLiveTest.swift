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

  private func pause() async { try? await Task.sleep(nanoseconds: 60_000_000) }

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

  func testEngineChoice() async {
    let saved = SpeechSettings.engine
    defer { SpeechSettings.engine = saved }
    UserDefaults.hamster.removeObject(forKey: "speech.engine")
    XCTAssertEqual(SpeechSettings.engine, .apple)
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
