//
//  LocalTranslator.swift
//
//  苹果的离线翻译，iOS 26 起可以在键盘里直接用。语言包只能在 App 里下载。
//

import Foundation
// 26.4 的 SDK 才有这里用到的全部接口
#if compiler(>=6.3)
import Translation
#endif

@MainActor
public enum LocalTranslator {
  public static var isSupported: Bool {
    #if compiler(>=6.3)
    if #available(iOS 26.0, *) { return true }
    #endif
    return false
  }

  public static func translate(_ text: String, to target: TranslateTarget) async throws -> String {
    let source = text.sourceLanguage, target = target.resolved(for: text)
    guard source != target else { return text }
    #if compiler(>=6.3)
    if #available(iOS 26.0, *) {
      let pair = "\(source)-\(target)"
      do {
        let session = try await session(pair, source.language, target.language)
        return try await session.translate(text).targetText
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // 出过错的不再用，下次重新建
        sessions[pair] = nil
        if case TranslationError.notInstalled = error { throw AssistantError.noLocalPack }
        throw error
      }
    }
    #endif
    throw AssistantError.noLocalSupport
  }

  #if compiler(>=6.3)
  /// 每对语言建一次，接着用。装的是 TranslationSession，存放处不能限定系统版本
  private static var sessions: [String: Any] = [:]

  @available(iOS 26.0, *)
  private static func session(_ pair: String, _ source: Locale.Language, _ target: Locale.Language) async throws -> TranslationSession {
    if let session = sessions[pair] as? TranslationSession { return session }
    var choices: [TranslationSession]
    if #available(iOS 26.4, *) {
      // 先用语言包，快；没下载时，开着 Apple 智能的手机也能译
      choices = [.lowLatency, .highFidelity].map { TranslationSession(installedSource: source, target: target, preferredStrategy: $0) }
    } else {
      choices = [TranslationSession(installedSource: source, target: target)]
    }
    for session in choices where await session.isReady {
      sessions[pair] = session
      return session
    }
    throw AssistantError.noLocalPack
  }
  #endif
}

@available(iOS 16.0, *)
public extension TranslateTarget {
  /// 语言包的代号
  var language: Locale.Language {
    switch self {
    case .auto, .chinese: return Locale.Language(identifier: "zh-Hans")
    case .english: return Locale.Language(identifier: "en")
    case .japanese: return Locale.Language(identifier: "ja")
    }
  }
}
