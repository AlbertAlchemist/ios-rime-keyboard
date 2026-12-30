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
  /// 等结果时已经有字了，可以不等、直接用
  @Published public private(set) var canConfirm = false
  /// 按住空格开始的，松手就结束
  public private(set) var isHolding = false

  /// 识别结果
  var onText: ((String) -> Void)?
  /// 还在说的时候，到目前为止识别出的文字；空串表示撤掉
  var onPartial: ((String) -> Void)?
  /// 字已经由 App 定下来了，不要再改
  var onLeave: (() -> Void)?
  /// 麦克风开好了，可以说了。只叫一次
  var onReady: (() -> Void)?
  var transcribe: (Data) async throws -> String = { try await AssistantClient().transcribe(wav: AssistantClient.wav(pcm: AssistantClient.trimmed(pcm: $0))) }
  /// 苹果本地识别，收着录音实时出字；nil 表示只用硅基流动
  var liveRecognizer: () -> LiveRecognizer? = {
    guard SpeechSettings.engine != .siliconflow, AppleSpeech.isSupported else { return nil }
    return { try await AppleSpeech.recognize($0, onPartial: $1) }
  }
  /// 苹果出字，松手后换成硅基流动的结果
  var finishesInCloud: () -> Bool = { SpeechSettings.engine == .both }
  /// 松手后最多等硅基流动几秒，说得长就多等一点
  var cloudWait: (_ seconds: Double) -> Double = { 3 + $0 / 20 }
  var hasKey: () -> Bool = { !AssistantSettings.apiKey.isEmpty }

  typealias LiveRecognizer = (AsyncStream<Data>, @escaping @MainActor (String) -> Void) async throws -> String

  static let unheard = "没听到说话"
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
  /// 松手后送去硅基流动的整段录音
  private var cloud: Task<String, Error>?

  /// 边说边识别：每次把到目前为止的整段送去识别，后面的结果会改正前面的
  private var draft: (task: Task<String, Error>, bytes: Int)?
  private var drafted: (text: String, bytes: Int)? {
    didSet { canConfirm = drafted?.text.isEmpty == false }
  }
  private var draftedBytes = 0
  /// 最后一次有人声的位置
  private var voicedBytes = 0
  private var loudest: CGFloat = 0
  private var released = Date()
  /// 看到图标以后，又等了多久麦克风才开好
  private var asked = Date()
  private var openingTime: TimeInterval = 0
  /// 其中系统开麦克风用的
  private var systemTime: TimeInterval = 0

  /// 声音是一小段一小段送来的，松手后多录这么久（秒），最后一个字才完整
  var tail = 0.15
  private var isTailing = false
  /// 最近一次自己往输入框里写字的时间
  private var shownAt = Date.distantPast

  /// 还没确定是长按，先把麦克风打开。这时录到的先存着，不是长按就丢掉
  private var isPreparing = false
  private var isPrepared = false
  private var early = Data()

  /// 这么多秒没打字了
  var isQuiet: (TimeInterval) -> Bool = { _ in true }

  /// 按住空格多久先开麦、多久算要说话。停下来以后才按的，多半就是要说话；正在打字时等久一点，免得打空格也开麦
  func holdTimes(usual: TimeInterval) -> (prepare: TimeInterval, talk: TimeInterval) {
    isQuiet(1) ? (min(0.1, usual), min(0.3, usual)) : (min(0.2, usual), usual)
  }

  /// 接上键盘。用过语音的人，趁不打字时把录音的网页备好（装的时候会卡住界面一小会儿），按住空格时能更快开始；没用过的不占内存
  func attach(to view: UIView) {
    guard microphone == nil else { return }
    let microphone = KeyboardMicrophone(host: view)
    microphone.onStart = { [weak self] in
      self?.systemTime = Double($0) / 1000
      self?.opened()
    }
    microphone.onAudio = { [weak self] in self?.append($0) }
    microphone.onFail = { [weak self] in self?.failed($0) }
    self.microphone = microphone
    guard !AssistantSettings.speechTiming.isEmpty else { return }
    Task { [weak self, weak microphone] in
      repeat {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
      } while self?.isQuiet(2) == false
      // 键盘已经收起的不装
      guard let microphone = microphone, self?.microphone === microphone else { return }
      microphone.warmUp()
    }
  }

  /// 键盘没开「允许完全访问」时，系统不让录音和联网，也读不到 Key
  public var hasAccess: () -> Bool = { true }

  public func start(holding: Bool) {
    confirm()
    guard state != .opening, state != .listening, state != .recognizing else { return }
    let isPreparing = isPreparing, early = early
    self.isPreparing = false
    self.early = Data()
    guard hasAccess() else {
      if isPreparing { microphone?.stop() }
      state = .failed(AssistantError.noAccess.localizedDescription, needsApp: false)
      return
    }
    let recognizer = liveRecognizer()
    guard recognizer != nil || hasKey() else {
      if isPreparing { microphone?.stop() }
      state = .failed(AssistantError.noKey.localizedDescription, needsApp: true)
      return
    }
    guard let microphone = microphone else { return }
    isHolding = holding
    willCancel = false
    if !holding { onReady = nil }
    finishWhenOpened = false
    resetAudio()
    liveProblem = nil
    asked = Date()
    state = .opening
    if let recognizer = recognizer { listen(with: recognizer) }
    if recognizer == nil || (finishesInCloud() && hasKey()) { AssistantClient().warmUp() }
    guard isPreparing else { return microphone.start() }
    guard isPrepared else { return }
    opened()
    if !early.isEmpty { append(early) }
  }

  /// 可能要说话：先打开麦克风，省下等它的时间
  func prepare() {
    switch state {
    case .idle, .failed: break
    default: return
    }
    guard !isPreparing, hasAccess(), let microphone = microphone else { return }
    isPreparing = true
    isPrepared = false
    early = Data()
    microphone.start()
  }

  /// 不是要说话，关掉
  func stopPreparing() {
    guard isPreparing else { return }
    isPreparing = false
    early = Data()
    microphone?.stop()
  }

  /// 接着打字、点别的地方：不等硅基流动了，看到什么就用什么
  public func confirm() {
    guard state == .recognizing, let shown = drafted?.text, !shown.isEmpty else { return }
    request?.cancel()
    deliver(shown, by: Self.unhurried)
  }

  /// 输入框变了。不是自己改的，就是用户点了输入框或者发出去了，字已经留下，别再动它
  func hostChanged() {
    guard state == .recognizing, canConfirm, Date().timeIntervalSince(shownAt) > 0.3 else { return }
    request?.cancel()
    note(Self.unhurried)
    resetAudio()
    state = .idle
    onLeave?()
  }

  private static let unhurried = "没等硅基流动，用了当时的字"

  private func show(_ text: String) {
    shownAt = Date()
    onPartial?(text)
  }

  /// 说完了，去识别
  public func finish() {
    isHolding = false
    switch state {
    case .opening:
      // 麦克风还没打开就松手了，当作没说
      cancel()
    case .listening:
      // 不到 0.3 秒，多半是误触
      guard audio.count > Self.bytesPerSecond * 3 / 10 else { return cancel() }
      released = Date()
      guard tail > 0 else {
        microphone?.stop()
        return recognize()
      }
      isTailing = true
      state = .recognizing
      request = Task { [weak self, tail] in
        try? await Task.sleep(nanoseconds: UInt64(tail * 1_000_000_000))
        guard !Task.isCancelled, let self = self, self.isTailing else { return }
        self.isTailing = false
        self.microphone?.stop()
        self.recognize()
      }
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
    confirm()
    cancel()
    isPreparing = false
    early = Data()
    microphone?.close()
    microphone = nil
  }

  private func discard() {
    if drafted != nil { show("") }
    resetAudio()
  }

  private func resetAudio() {
    // 还在收最后一点声音就被打断，麦克风也要关
    if isTailing { microphone?.stop() }
    isTailing = false
    live?.task.cancel()
    live = nil
    cloud?.cancel()
    cloud = nil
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
    if isPreparing {
      isPrepared = true
      return
    }
    guard state == .opening else {
      microphone?.stop()
      return
    }
    openingTime = Date().timeIntervalSince(asked)
    state = .listening
    onReady?()
    onReady = nil
  }

  func append(_ data: Data) {
    if isPreparing { return early.append(data) }
    guard state == .listening || isTailing else { return }
    audio.append(data)
    live?.feed.yield(data)
    level = Self.level(of: data)
    loudest = max(loudest, level)
    if level > max(0.2, loudest * 0.5) { voicedBytes = audio.count }
    sendDraft()
    if state == .listening, audio.count >= Self.bytesPerSecond * Self.maxSeconds { finish() }
  }

  private func failed(_ message: String) {
    // 还不知道是不是要说话，先不打扰；真要说话时会再开一次
    if isPreparing { return isPreparing = false }
    // 说到一半断了，已经录到的照样识别
    if state == .listening, audio.count > Self.bytesPerSecond {
      released = Date()
      return recognize()
    }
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
        if AssistantSettings.streamsSpeech { self.show(text) }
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
      self.show(text)
    }
  }

  private func recognize() {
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
      if finishesInCloud(), hasKey() { return finishInCloud(live.task) }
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
          self.state = .failed(Self.unheard, needsApp: false)
        } else {
          self.state = .failed(Self.reason(error), needsApp: false)
        }
      }
    }
  }

  /// 苹果已经出了字，再等硅基流动的结果来替换；没网、出错、太慢就留下苹果的
  private func finishInCloud(_ apple: Task<String, Error>) {
    let audio = audio, transcribe = transcribe
    let limit = cloudWait(Double(audio.count) / Double(Self.bytesPerSecond))
    let cloud = Task { try await transcribe(audio) }
    self.cloud = cloud
    request = Task { [weak self] in
      let reply = await Self.result(of: cloud, within: limit)
      guard !Task.isCancelled else { return }
      if case .success(let text)? = reply, Self.hasWords(text) {
        self?.deliver(text, by: "苹果出字，硅基流动定稿")
        return
      }
      let problem: String
      switch reply {
      case nil: problem = "太慢"
      case .success: problem = Self.unheard
      case .failure(let error): problem = error.localizedDescription
      }
      var text = (try? await apple.value) ?? ""
      guard !Task.isCancelled else { return }
      if text.isEmpty { text = self?.drafted?.text ?? "" }
      if !text.isEmpty {
        self?.deliver(text, by: "苹果本地，硅基流动没用上：\(problem)")
        return
      }
      // 苹果什么都没认出来，只能等硅基流动
      let late = await cloud.result
      guard !Task.isCancelled, let self = self else { return }
      if case .success(let text) = late, Self.hasWords(text) { return self.deliver(text, by: SpeechEngine.siliconflow.title) }
      self.discard()
      if case .failure(let error) = late, !Self.isEmpty(error) {
        self.state = .failed(Self.reason(error), needsApp: false)
      } else {
        self.state = .failed(Self.unheard, needsApp: false)
      }
    }
  }

  private static func isEmpty(_ error: Error) -> Bool {
    if case AssistantError.empty = error { return true }
    return false
  }

  /// 只有标点不算听到了
  private static func hasWords(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }

  /// 等一段时间，没等到就是 nil；那个任务不会被取消
  private static func result(of task: Task<String, Error>, within seconds: Double) async -> Result<String, Error>? {
    let (stream, first) = AsyncStream<Result<String, Error>?>.makeStream()
    let answer = Task { first.yield(await task.result) }
    let timer = Task {
      try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
      first.yield(nil)
    }
    defer { answer.cancel(); timer.cancel() }
    for await result in stream { return result }
    return nil
  }

  private static func reason(_ error: Error) -> String {
    error is CancellationError ? "识别超时" : error.localizedDescription
  }

  private func deliver(_ text: String, by source: String? = nil) {
    note(source)
    drafted = nil
    resetAudio()
    state = .idle
    onText?(text)
  }

  private func note(_ source: String?) {
    let engine = source ?? liveProblem.map { "硅基流动，苹果本地没用上：\($0)" } ?? (live == nil ? SpeechEngine.siliconflow : .apple).title
    AssistantSettings.speechTiming = String(format: "开麦等了 %.2f 秒（系统用了 %.2f 秒），说了 %.1f 秒，松手后等了 %.1f 秒", openingTime, systemTime, Double(audio.count) / Double(Self.bytesPerSecond), Date().timeIntervalSince(released)) + "（\(engine)）"
  }

  /// 预览界面用：直接摆出某个状态
  public func preview(_ state: State, text: String = "", willCancel: Bool = false) {
    resetAudio()
    if !text.isEmpty {
      drafted = (text, -1)
      show(text)
    }
    self.willCancel = willCancel
    self.state = state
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
