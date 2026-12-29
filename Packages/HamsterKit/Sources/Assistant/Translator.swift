//
//  Translator.swift
//
//  翻译用哪一种：本地，或某一家在线服务。
//

import Foundation

public enum TranslateEngine: String, CaseIterable, Identifiable {
  case local, siliconflow, openai, claude, gemini, deepseek

  /// 要填 Key 的几家
  public static let online = allCases.filter { $0 != .local }
  /// 收费的几家。推荐的模型见 models.json
  public static let paid = online.filter { $0 != .siliconflow }

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .local: return "本地（苹果离线翻译）"
    case .siliconflow: return "硅基流动"
    case .openai: return "OpenAI"
    case .claude: return "Claude"
    case .gemini: return "Gemini"
    case .deepseek: return "DeepSeek"
    }
  }

  /// 固定的服务地址。硅基流动的可以改，见 AssistantSettings.baseURL
  var baseURL: String? {
    switch self {
    case .local, .siliconflow: return nil
    case .openai: return "https://api.openai.com/v1"
    case .claude: return "https://api.anthropic.com/v1"
    case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
    case .deepseek: return "https://api.deepseek.com"
    }
  }

  /// 最便宜里最新的。硅基流动用免费的
  public var defaultModel: String {
    switch self {
    case .local, .siliconflow: return AssistantSettings.defaultTranslateModel
    case .openai: return "gpt-6-luna"
    case .claude: return "claude-haiku-5-5"
    case .gemini: return "gemini-2.5-flash-lite"
    case .deepseek: return "deepseek-flash"
    }
  }
}

public enum Translator {
  /// 按设置里选的翻译
  public static func translate(_ text: String, to target: TranslateTarget) async throws -> String {
    try await translate(text, to: target, engine: AssistantSettings.translateEngine) {
      try await AssistantClient(engine: $0).translate(text, to: target)
    }
  }

  /// 本地译不了时，填过硅基流动 Key 的接着用它（免费），没填就把原因说出来。不会自己去用收费的
  static func translate(
    _ text: String, to target: TranslateTarget, engine: TranslateEngine,
    hasBackup: () -> Bool = { !AssistantSettings.apiKey.isEmpty },
    local: (String, TranslateTarget) async throws -> String = LocalTranslator.translate,
    online: (TranslateEngine) async throws -> String
  ) async throws -> String {
    guard engine == .local else { return try await online(engine) }
    do {
      return try await local(text, target)
    } catch {
      guard !(error is CancellationError), hasBackup() else { throw error }
      return try await online(.siliconflow)
    }
  }
}
