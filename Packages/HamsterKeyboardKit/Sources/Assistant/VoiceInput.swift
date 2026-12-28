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

  static let maxSeconds = 60
  private static let bytesPerSecond = 32000

  private var microphone: KeyboardMicrophone?
  private var audio = Data()
  private var finishWhenOpened = false
  private var request: Task<Void, Never>?

  /// 提前把网页备好，按下空格时能更快开始录音
  func attach(to view: UIView) {
    guard microphone == nil else { return }
    let microphone = KeyboardMicrophone(host: view)
    microphone.onStart = { [weak self] in self?.opened() }
    microphone.onAudio = { [weak self] in self?.append($0) }
    microphone.onFail = { [weak self] in self?.failed($0) }
    self.microphone = microphone
  }

  public func start(holding: Bool) {
    guard state != .opening, state != .listening, state != .recognizing else { return }
    guard !AssistantSettings.apiKey.isEmpty else {
      state = .failed(AssistantError.noKey.localizedDescription, needsApp: true)
      return
    }
    guard let microphone = microphone else { return }
    isHolding = holding
    willCancel = false
    finishWhenOpened = false
    audio = Data()
    level = 0
    state = .opening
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
    audio = Data()
    level = 0
    state = .idle
  }

  /// 键盘收起
  func close() {
    cancel()
    microphone?.close()
    microphone = nil
  }

  private func opened() {
    guard state == .opening else {
      microphone?.stop()
      return
    }
    state = .listening
  }

  private func append(_ data: Data) {
    guard state == .listening else { return }
    audio.append(data)
    level = Self.level(of: data)
    if audio.count >= Self.bytesPerSecond * Self.maxSeconds { finish() }
  }

  private func failed(_ message: String) {
    // 说到一半断了，已经录到的照样识别
    if state == .listening, audio.count > Self.bytesPerSecond { return recognize() }
    guard state == .opening || state == .listening else { return }
    level = 0
    state = .failed(message, needsApp: true)
  }

  private func recognize() {
    let wav = AssistantClient.wav(pcm: audio)
    audio = Data()
    level = 0
    state = .recognizing
    request = Task { [weak self] in
      do {
        let text = try await AssistantClient().transcribe(wav: wav)
        guard !Task.isCancelled, let self = self else { return }
        self.state = .idle
        self.onText?(text)
      } catch {
        guard !Task.isCancelled, let self = self else { return }
        if case AssistantError.empty = error {
          self.state = .failed("没听到说话", needsApp: false)
        } else {
          self.state = .failed(error.localizedDescription, needsApp: false)
        }
      }
    }
  }

  static func level(of pcm: Data) -> CGFloat {
    let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    guard !samples.isEmpty else { return 0 }
    let sum = samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
    let decibels = 10 * log10(max(sum / Double(samples.count), 1e-9))
    return CGFloat(min(max((decibels + 55) / 45, 0), 1))
  }
}
