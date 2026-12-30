//
//  AppleSpeech.swift
//
//  苹果自带的本地语音识别，需要 iOS 26。模型在系统的进程里跑，不联网，也不需要语音识别权限。
//
//  优先用 SpeechTranscriber，认得更准；手机不支持时才用 DictationTranscriber。
//

import AVFoundation
import Speech

public enum AppleSpeech {
  public enum Status {
    case unsupported, missing, downloading, installed
  }

  enum Failure: LocalizedError {
    case unsupported, missing

    var errorDescription: String? {
      switch self {
      case .unsupported: return "这台设备不支持苹果本地识别"
      case .missing: return "还没下载苹果语音模型"
      }
    }
  }

  public static var isSupported: Bool {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) { return true }
    #endif
    return false
  }

  public static func status(_ language: SpeechLanguage) async -> Status {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), let transcriber = await transcriber(language) { return await status(of: transcriber) }
    #endif
    return .unsupported
  }

  /// 下载模型，并让系统替本 App 留着。已经有了就很快返回
  public static func install(_ language: SpeechLanguage, onProgress: @MainActor (Progress) -> Void) async throws {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), let transcriber = await transcriber(language) {
      try await AssetInventory.reserve(locale: transcriber.locale)
      guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber.module]) else { return }
      await onProgress(request.progress)
      return try await request.downloadAndInstall()
    }
    #endif
    throw Failure.unsupported
  }

  /// 边收边识别。audio 是 16 kHz 单声道 16 位 PCM，结束后返回全文；onPartial 给出到目前为止的全文。
  /// 边说边出字的快速模式常漏标点，尤其是句尾和问号；说完用准确模式把整段重听一遍再定，约 0.1 秒
  public static func recognize(
    _ audio: AsyncStream<Data>,
    language: SpeechLanguage = SpeechSettings.language,
    onPartial: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), let transcriber = await transcriber(language) {
      guard await status(of: transcriber) == .installed else { throw Failure.missing }
      let recording = Recording()
      let quick = try await recognize(audio.map { recording.keep($0) }, with: transcriber, onPartial: onPartial)
      guard transcriber.isFast, let careful = await self.transcriber(language, isFast: false) else { return quick }
      let again = AsyncStream<Data> { stream in
        recording.pieces.forEach { stream.yield($0) }
        stream.finish()
      }
      // 重听不成就用刚才的
      let text = (try? await recognize(again, with: careful) { _ in }) ?? ""
      try Task.checkCancellation()
      return text.isEmpty ? quick : text
    }
    #endif
    throw Failure.unsupported
  }

  /// 苹果会在中文标点前、数字和英文旁边加空格，去掉；英文单词之间的留着。
  /// 没人说话时 SpeechTranscriber 常听成一个 you，当作没听到
  static func tidy(_ text: String) -> String {
    let wide = "[\\p{Han}\\p{Hiragana}\\p{Katakana}，。？！、；：]"
    let tidied = text.replacingOccurrences(of: "(?<=\(wide)) +| +(?=\(wide))", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return tidied.lowercased() == "you" ? "" : tidied
  }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
extension AppleSpeech {
  /// 说过的话，留着重听。写完才会读
  private final class Recording: @unchecked Sendable {
    private(set) var pieces: [Data] = []

    func keep(_ piece: Data) -> Data {
      pieces.append(piece)
      return piece
    }
  }

  /// 两种识别器的差别只在这里
  private struct Transcriber {
    let module: any SpeechModule
    let locale: Locale
    let installed: [Locale]
    var isFast = false
    /// 逐条给出识别结果，后一个参数表示这条不会再改
    let read: (@MainActor (String, Bool) -> Void) async throws -> Void
  }

  private static func transcriber(_ language: SpeechLanguage, isFast: Bool = true) async -> Transcriber? {
    let wanted = Locale(identifier: language.rawValue)
    if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
      // 不加 fastResults 的话，说完一大段才出字
      let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: isFast ? [.volatileResults, .fastResults] : [], attributeOptions: [])
      return Transcriber(module: module, locale: locale, installed: await SpeechTranscriber.installedLocales, isFast: isFast) { receive in
        for try await result in module.results { await receive(String(result.text.characters), result.isFinal) }
      }
    }
    if let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) {
      let module = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
      return Transcriber(module: module, locale: locale, installed: await DictationTranscriber.installedLocales) { receive in
        for try await result in module.results { await receive(String(result.text.characters), result.isFinal) }
      }
    }
    return nil
  }

  private static func status(of transcriber: Transcriber) async -> Status {
    // AssetInventory 只看本进程登记过的；App 下载好的，键盘要从 installedLocales 里才看得到
    if transcriber.installed.contains(where: { $0.identifier == transcriber.locale.identifier }) { return .installed }
    switch await AssetInventory.status(forModules: [transcriber.module]) {
    case .installed: return .installed
    case .downloading: return .downloading
    case .supported: return .missing
    default: return .unsupported
    }
  }

  private static func recognize(
    _ audio: some AsyncSequence<Data, Never> & Sendable,
    with transcriber: Transcriber,
    onPartial: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    let recorded = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module], considering: recorded) ?? recorded
    let converter = format == recorded ? nil : AVAudioConverter(from: recorded, to: format)
    let analyzer = SpeechAnalyzer(modules: [transcriber.module], options: .init(priority: .userInitiated, modelRetention: .whileInUse))
    return try await withTaskCancellationHandler {
      async let text = read(transcriber, onPartial: onPartial)
      // 模型载入时说的话都在 audio 里排着，不会丢
      try await analyzer.prepareToAnalyze(in: format)
      let end = try await analyzer.analyzeSequence(audio.compactMap { data in
        buffer(data, format: recorded).flatMap { converter == nil ? $0 : convert($0, with: converter!) }.map { AnalyzerInput(buffer: $0) }
      })
      if let end { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
      return try await text
    } onCancel: {
      Task { await analyzer.cancelAndFinishNow() }
    }
  }

  private static func read(_ transcriber: Transcriber, onPartial: @escaping @MainActor (String) -> Void) async throws -> String {
    var done = ""
    try await transcriber.read { piece, isFinal in
      let text = done + piece
      if isFinal { done = text }
      let shown = tidy(text)
      if !shown.isEmpty { onPartial(shown) }
    }
    try Task.checkCancellation()
    return tidy(done)
  }

  private static func buffer(_ data: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let frames = AVAudioFrameCount(data.count / 2)
    guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
    buffer.frameLength = frames
    data.copyBytes(to: UnsafeMutableRawBufferPointer(start: buffer.int16ChannelData![0], count: Int(frames) * 2))
    return buffer
  }

  private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
    let frames = Double(buffer.frameLength) * converter.outputFormat.sampleRate / buffer.format.sampleRate
    guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(frames) + 64) else { return nil }
    var isRead = false
    converter.convert(to: output, error: nil) { _, status in
      status.pointee = isRead ? .noDataNow : .haveData
      defer { isRead = true }
      return isRead ? nil : buffer
    }
    return output.frameLength > 0 ? output : nil
  }
}
#endif
