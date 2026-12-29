//
//  VoiceInput.swift
//
//  录音 → 识别 → 上屏 的流程。
//

import Combine
import HamsterKit
import UIKit

@MainActor
public final class VoiceInput: ObservableObject {
  public enum State: Equatable {
    case idle
    case opening
    case listening
    case recognizing
    case failed(String, needsApp: Bool)
  }

  @Published public private(set) var state: State = .idle
  /// 音量 0...1
  @Published public private(set) var level: CGFloat = 0
  /// 手指上滑到取消区
  @Published public var willCancel = false
  /// 按住空格开始的，松手就结束
  public private(set) var isHolding = false

  /// 识别结果
  var onText: ((String) -> Void)?
  /// 还在说的时候，到目前为止识别出的文字；空串表示撤掉
  var onPartial: ((String) -> Void)?
  var transcribe: (Data) async throws -> String = { try await AssistantClient().transcribe(wav: AssistantClient.wav(pcm: AssistantClient.trimmed(pcm: $0))) }
  /// 苹果本地识别，收着录音实时出字；nil 表示用硅基流动
  var liveRecognizer: () -> LiveRecognizer? = {
    guard SpeechSettings.engine == .apple, AppleSpeech.isSupported else { return nil }
    return { try await AppleSpeech.recognize($0, onPartial: $1) }
  }
  var hasKey: () -> Bool = { !AssistantSettings.apiKey.isEmpty }

  typealias LiveRecognizer = (AsyncStream<Data>, @escaping @MainActor (String) -> Void) async throws -> String

  static let maxSeconds = 60
  private static let bytesPerSecond = 32000

  private var microphone: KeyboardMicrophone?
  private var audio = Data()
  private var finishWhenOpened = false
  private var request: Task<Void, Never>?

  /// 正在进行的苹果本地识别
  private var live: (task: Task<String, Error>, feed: AsyncStream<Data>.Continuation)?
  /// 苹果本地这次没用上的原因
  private var liveProblem: String?

  /// 边说边识别：每次把到目前为止的整段送去识别，后面的结果会改正前面的
  private var draft: (task: Task<String, Error>, bytes: Int)?
  private var drafted: (text: String, bytes: Int)?
  private var draftedBytes = 0
  /// 最后一次有人声的位置
  private var voicedBytes = 0
  private var loudest: CGFloat = 0
  private var released = Date()

  /// 提前把网页备好，按下空格时能更快开始录音
  func attach(to view: UIView) {
    guard microphone == nil else { return }
    let microphone = KeyboardMicrophone(host: view)
    microphone.onStart = { [weak self] in self?.opened() }
    microphone.onAudio = { [weak self] in self?.append($0) }
    microphone.onFail = { [weak self] in self?.failed($0) }
    self.microphone = microphone
  }

  /// 键盘没开「允许完全访问」时，系统不让录音和联网，也读不到 Key
  public var hasAccess: () -> Bool = { true }

  public func start(holding: Bool) {
    guard state != .opening, state != .listening, state != .recognizing else { return }
    guard hasAccess() else {
      state = .failed(AssistantError.noAccess.localizedDescription, needsApp: false)
      return
    }
    let recognizer = liveRecognizer()
    guard recognizer != nil || hasKey() else {
      state = .failed(AssistantError.noKey.localizedDescription, needsApp: true)
      return
    }
    guard let microphone = microphone else { return }
    isHolding = holding
    willCancel = false
    finishWhenOpened = false
    resetAudio()
    liveProblem = nil
    state = .opening
    if let recognizer = recognizer { listen(with: recognizer) } else { AssistantClient().warmUp() }
    microphone.start()
  }

  /// 说完了，去识别
  public func finish() {
    isHolding = false
    switch state {
    case .opening:
      // 麦克风还没打开就松手了，当作没说
      cancel()
    case .listening:
      microphone?.stop()
      // 不到 0.3 秒，多半是误触
      guard audio.count > Self.bytesPerSecond * 3 / 10 else { return cancel() }
      recognize()
    default: break
    }
  }

  public func cancel() {
    isHolding = false
    willCancel = false
    request?.cancel()
    request = nil
    microphone?.stop()
    discard()
    state = .idle
  }

  /// 键盘收起
  func close() {
    cancel()
    microphone?.close()
    microphone = nil
  }

  private func discard() {
    if drafted != nil { onPartial?("") }
    resetAudio()
  }

  private func resetAudio() {
    live?.task.cancel()
    live = nil
    draft?.task.cancel()
    draft = nil
    drafted = nil
    draftedBytes = 0
    voicedBytes = 0
    loudest = 0
    audio = Data()
    level = 0
  }

  func opened() {
    guard state == .opening else {
      microphone?.stop()
      return
    }
    state = .listening
  }

  func append(_ data: Data) {
    guard state == .listening else { return }
    audio.append(data)
    live?.feed.yield(data)
    level = Self.level(of: data)
    loudest = max(loudest, level)
    if level > max(0.2, loudest * 0.5) { voicedBytes = audio.count }
    sendDraft()
    if audio.count >= Self.bytesPerSecond * Self.maxSeconds { finish() }
  }

  private func failed(_ message: String) {
    // 说到一半断了，已经录到的照样识别
    if state == .listening, audio.count > Self.bytesPerSecond { return recognize() }
    guard state == .opening || state == .listening else { return }
    discard()
    state = .failed(message, needsApp: true)
  }

  private func listen(with recognizer: @escaping LiveRecognizer) {
    let (stream, feed) = AsyncStream<Data>.makeStream()
    let task = Task {
      try await recognizer(stream) { [weak self] text in
        guard !Task.isCancelled, let self = self else { return }
        // 只是说到一半的，留着出错时用
        self.drafted = (text, -1)
        if AssistantSettings.streamsSpeech { self.onPartial?(text) }
      }
    }
    live = (task, feed)
    Task { [weak self] in
      if case .failure(let error) = await task.result { self?.liveFailed(error, task) }
    }
  }

  /// 还在说，苹果本地用不了：有 Key 就接着录，换硅基流动认；没有就到此为止，认出来的留下
  private func liveFailed(_ error: Error, _ task: Task<String, Error>) {
    guard live?.task == task, state == .opening || state == .listening else { return }
    guard hasKey() else {
      microphone?.stop()
      released = Date()
      if let drafted = drafted { return deliver(drafted.text) }
      resetAudio()
      state = .failed(error.localizedDescription, needsApp: true)
      return
    }
    live = nil
    liveProblem = error.localizedDescription
    AssistantClient().warmUp()
  }

  /// 有新说的话就送一次。说得越长隔得越久；停顿时马上送，松手时往往已经有结果了
  private func sendDraft() {
    guard live == nil, AssistantSettings.streamsSpeech, draft == nil, voicedBytes > draftedBytes else { return }
    let seconds = Double(audio.count) / Double(Self.bytesPerSecond)
    let fresh = Double(audio.count - draftedBytes) / Double(Self.bytesPerSecond)
    let quiet = Double(audio.count - voicedBytes) / Double(Self.bytesPerSecond)
    guard fresh >= max(0.8, seconds / 12) || (quiet >= 0.25 && fresh >= 0.5) else { return }
    let bytes = audio.count, audio = audio, transcribe = transcribe
    draftedBytes = bytes
    let task = Task { try await transcribe(audio) }
    draft = (task, bytes)
    Task { [weak self] in
      let text = try? await task.value
      guard let self = self, self.draft?.task == task else { return }
      self.draft = nil
      guard self.state == .listening, let text = text else { return }
      self.drafted = (text, bytes)
      self.onPartial?(text)
    }
  }

  private func recognize() {
    released = Date()
    let audio = audio, voiced = voicedBytes, transcribe = transcribe
    level = 0
    // 停顿后没再说话：刚才那次就是完整的
    if let drafted = drafted, drafted.bytes >= voiced { return deliver(drafted.text) }
    let pending = live?.task ?? draft.flatMap { $0.bytes >= voiced ? $0.task : nil }
    if pending == nil { draft?.task.cancel() }
    draft = nil
    state = .recognizing
    if let live = live {
      live.feed.finish()
      // 平时不到一秒；卡住了就当失败
      Task {
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        live.task.cancel()
      }
    }
    request = Task { [weak self] in
      do {
        var text: String?
        do {
          text = try await pending?.value
        } catch {
          guard !Task.isCancelled, let self = self, self.hasKey() else { throw error }
          if self.live != nil { self.liveProblem = Self.reason(error) }
        }
        if text == nil { text = try await transcribe(audio) }
        guard !Task.isCancelled, let self = self else { return }
        guard let text = text, !text.isEmpty else { throw AssistantError.empty }
        self.deliver(text)
      } catch {
        guard !Task.isCancelled, let self = self else { return }
        // 网络断了也别丢掉已经认出来的
        if let drafted = self.drafted { return self.deliver(drafted.text) }
        self.resetAudio()
        if case AssistantError.empty = error {
          self.state = .failed("没听到说话", needsApp: false)
        } else {
          self.state = .failed(Self.reason(error), needsApp: false)
        }
      }
    }
  }

  private static func reason(_ error: Error) -> String {
    error is CancellationError ? "识别超时" : error.localizedDescription
  }

  private func deliver(_ text: String) {
    let engine = liveProblem.map { "硅基流动，苹果本地没用上：\($0)" } ?? (live == nil ? SpeechEngine.siliconflow : .apple).title
    AssistantSettings.speechTiming = String(format: "说了 %.1f 秒，松手后等了 %.1f 秒", Double(audio.count) / Double(Self.bytesPerSecond), Date().timeIntervalSince(released)) + "（\(engine)）"
    drafted = nil
    resetAudio()
    state = .idle
    onText?(text)
  }

  /// 测试用：跳过真的麦克风
  func beginForTesting() {
    resetAudio()
    liveProblem = nil
    if let recognizer = liveRecognizer() { listen(with: recognizer) }
    state = .listening
  }

  static func level(of pcm: Data) -> CGFloat {
    let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    guard !samples.isEmpty else { return 0 }
    let sum = samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
    let decibels = 10 * log10(max(sum / Double(samples.count), 1e-9))
    return CGFloat(min(max((decibels + 55) / 45, 0), 1))
  }
}
