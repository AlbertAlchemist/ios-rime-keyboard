//
//  ModelUpdate.swift
//
//  模型的自动更换。服务商的接口不给价格，所以只按仓库的 models.json 换。
//  硅基流动只在免费名单里换，不会换到收费的；其他四家只跟着推荐的（最便宜里最新的）走。
//

import Foundation

public struct FreeModels: Codable, Equatable {
  public var translate: [String]
  public var speech: [String]
  /// 收费的几家各推荐一个，键是 TranslateEngine 的名字
  public var recommended: [String: String]?

  public static let source = URL(string: "https://raw.githubusercontent.com/AlbertAlchemist/ios-rime-keyboard/main/models.json")!

  public static func fetch(_ session: URLSession = .shared) async throws -> FreeModels {
    let request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AssistantError.server((response as? HTTPURLResponse)?.statusCode ?? 0, "") }
    return try JSONDecoder().decode(FreeModels.self, from: data)
  }
}

public enum ModelUpdate {
  /// 该换成哪个，nil 表示不用换。
  /// free 新的在前；known 是以前出现在名单里的：自己另选的模型不在里面，只要还能用就不动
  public static func next(current: String, free: [String], known: Set<String>, available: [String]) -> String? {
    guard !available.isEmpty, let best = free.first(where: available.contains), best != current else { return nil }
    let isOurs = known.contains(current) || free.contains(current)
    return isOurs || !available.contains(current) ? best : nil
  }

  /// 检查并更换，返回给人看的结果
  public static func run() async -> String {
    let hasPaid = TranslateEngine.paid.contains { !AssistantSettings.apiKey(for: $0).isEmpty }
    guard hasPaid || !AssistantSettings.apiKey.isEmpty else { return "没填 API Key，跳过模型" }
    do {
      let list = try await FreeModels.fetch()
      let notes = await [runFree(list)] + follow(list.recommended ?? [:])
      return notes.contains { !$0.isEmpty } ? notes.filter { !$0.isEmpty }.joined(separator: "；") : "模型已是最新"
    } catch {
      return "模型没查成：\(error.localizedDescription)"
    }
  }

  /// 收费的几家：还在用以前推荐的，试用成功就换成新推荐的。自己另选的不动
  static func follow(
    _ recommended: [String: String],
    hasKey: (TranslateEngine) -> Bool = { !AssistantSettings.apiKey(for: $0).isEmpty },
    works: (AssistantClient) async -> Bool = translates
  ) async -> [String] {
    let known = AssistantSettings.knownRecommendedModels
    var notes: [String] = []
    for engine in TranslateEngine.paid {
      let current = AssistantSettings.translateModel(for: engine)
      guard let new = recommended[engine.rawValue], new != current, known.contains(current), hasKey(engine) else { continue }
      if await works(AssistantClient(engine: engine, translateModel: new)) {
        AssistantSettings.setTranslateModel(new, for: engine)
        notes.append("\(engine.title) 换成 \(new)")
      } else {
        notes.append("\(new) 试用没通过，\(engine.title) 仍用原来的")
      }
    }
    AssistantSettings.knownRecommendedModels = known.union(recommended.values)
    return notes
  }

  /// 硅基流动
  private static func runFree(_ free: FreeModels) async -> String {
    guard !AssistantSettings.apiKey.isEmpty else { return "" }
    guard AssistantSettings.baseURL == AssistantSettings.defaultBaseURL else { return "用的不是硅基流动，免费模型不自动更换" }
    do {
      let known = AssistantSettings.knownFreeModels
      let client = AssistantClient()
      var notes: [String] = []
      let translate = AssistantSettings.translateModel
      if let new = next(current: translate, free: free.translate, known: known, available: try await client.models(speech: false)) {
        notes.append(await tryOut(new, speech: false) ? "翻译换成 \(new)" : "\(new) 试用没通过，翻译仍用原来的")
      } else if known.contains(translate), !free.translate.contains(translate) {
        notes.append("注意：\(translate) 可能不再免费")
      }
      let speech = AssistantSettings.speechModel
      if let new = next(current: speech, free: free.speech, known: known, available: try await client.models(speech: true)) {
        notes.append(await tryOut(new, speech: true) ? "语音换成 \(new)" : "\(new) 试用没通过，语音仍用原来的")
      } else if known.contains(speech), !free.speech.contains(speech) {
        notes.append("注意：\(speech) 可能不再免费")
      }
      AssistantSettings.knownFreeModels = known.union(free.translate + free.speech)
      return notes.joined(separator: "；")
    } catch {
      return "硅基流动没查成：\(error.localizedDescription)"
    }
  }

  /// 真的译一次
  static func translates(_ client: AssistantClient) async -> Bool {
    guard let text = try? await client.translate("你好", to: .english) else { return false }
    return text.count < 60 && (text.lowercased().contains("hello") || text.lowercased().contains("hi"))
  }

  /// 真的用一次，能用才换
  private static func tryOut(_ model: String, speech: Bool) async -> Bool {
    var client = AssistantClient()
    if speech {
      client.speechModel = model
      do { _ = try await client.transcribe(wav: AssistantClient.wav(pcm: Data(count: 32000))) }
      // 送去的是一秒静音，没有文字是正常的
      catch AssistantError.empty {}
      catch { return false }
      AssistantSettings.speechModel = model
    } else {
      client.translateModel = model
      guard await translates(client) else { return false }
      AssistantSettings.translateModel = model
    }
    return true
  }
}
