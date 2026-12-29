//
//  AssistantClient.swift
//
//  翻译与语音识别请求。默认是硅基流动，或任何兼容 OpenAI 格式的服务；翻译还可以换成别家，见 TranslateEngine。
//

import Foundation

public enum TranslateTarget: String, CaseIterable {
  case auto, chinese, english, japanese

  public var title: String {
    switch self {
    case .auto: return "自动"
    case .chinese: return "中文"
    case .english: return "英文"
    case .japanese: return "日文"
    }
  }

  /// 自动：中文译成英文，其他译成中文
  public func resolved(for text: String) -> TranslateTarget {
    guard self == .auto else { return self }
    return text.isMostlyChinese ? .english : .chinese
  }
}

public extension String {
  /// 有汉字且没有假名，算中文
  var isMostlyChinese: Bool {
    var han = 0
    for scalar in unicodeScalars {
      switch scalar.value {
      case 0x3040 ... 0x30FF: return false
      case 0x3400 ... 0x9FFF: han += 1
      default: break
      }
    }
    return han > 0
  }

  /// 原文是哪种语言，只分中英日，本地翻译要用
  var sourceLanguage: TranslateTarget {
    if isMostlyChinese { return .chinese }
    return unicodeScalars.contains { (0x3040 ... 0x30FF).contains($0.value) } ? .japanese : .english
  }

  /// 简体转繁体
  var traditionalChinese: String {
    applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? self
  }
}

public enum AssistantError: LocalizedError {
  case noKey
  case noAccess
  case badURL
  case server(Int, String)
  case empty
  case refused
  case noLocalPack
  case noLocalSupport

  public var errorDescription: String? {
    switch self {
    case .noKey: return "还没填 API Key"
    case .noAccess: return "请先在系统设置里打开「允许完全访问」"
    case .badURL: return "服务地址不对"
    case .server(401, _), .server(403, _): return "API Key 无效或没有权限"
    case .server(402, _): return "账户余额不足"
    case .server(429, _): return "请求太频繁，稍后再试"
    case .server(let code, let message): return "服务出错 \(code) \(message)"
    case .empty: return "服务没有返回内容"
    case .refused: return "服务商拒绝翻译这段话"
    case .noLocalPack: return "还没下载离线语言包，去 App 里点一下下载"
    case .noLocalSupport: return "这个系统不能本地翻译，去 App 里换一个翻译服务"
    }
  }
}

public struct AssistantClient {
  public var baseURL: String
  public var apiKey: String
  public var translateModel: String
  public var speechModel: String
  /// 翻译请求按哪家的格式写
  public private(set) var engine = TranslateEngine.siliconflow
  var session: URLSession = .shared

  public init(
    baseURL: String = AssistantSettings.baseURL,
    apiKey: String = AssistantSettings.apiKey,
    translateModel: String = AssistantSettings.translateModel,
    speechModel: String = AssistantSettings.speechModel
  ) {
    self.baseURL = baseURL
    self.apiKey = apiKey
    self.translateModel = translateModel
    self.speechModel = speechModel
  }

  /// 翻译用的，地址、Key 和模型都是这一家的
  public init(engine: TranslateEngine, apiKey: String? = nil, translateModel: String? = nil) {
    self.init(
      baseURL: engine.baseURL ?? AssistantSettings.baseURL,
      apiKey: apiKey ?? AssistantSettings.apiKey(for: engine),
      translateModel: translateModel ?? AssistantSettings.translateModel(for: engine)
    )
    self.engine = engine
  }

  // MARK: - 翻译

  /// 自己改过的措辞，{target} 是语言，{text} 是原文
  public static var promptTemplate: String?

  public static func translatePrompt(_ text: String, to target: TranslateTarget) -> String {
    let target = target.resolved(for: text)
    if let template = promptTemplate, template.contains("{text}") {
      return template.replacingOccurrences(of: "{target}", with: target.title).replacingOccurrences(of: "{text}", with: text)
    }
    if target == .chinese || text.isMostlyChinese {
      return "把下面的文本翻译成\(target.title)，不要额外解释。\n\n\(text)"
    }
    let name = target == .japanese ? "Japanese" : "English"
    return "Translate the following segment into \(name), without additional explanation.\n\n\(text)"
  }

  /// quick：关掉或压低思考，译得快。各家写法不同，有的模型不认
  public func translateRequest(_ text: String, to target: TranslateTarget, quick: Bool = true) throws -> URLRequest {
    var body: [String: Any] = [
      "model": translateModel,
      "messages": [["role": "user", "content": Self.translatePrompt(text, to: target)]],
    ]
    switch engine {
    case .local, .siliconflow:
      body["temperature"] = 0.3
      body["stream"] = false
    case .openai:
      if quick { body["reasoning_effort"] = "none" }
    case .gemini:
      // 3 以后的不能关，只能压低
      if quick { body["reasoning_effort"] = translateModel.hasPrefix("gemini-2.5") ? "none" : "low" }
    case .deepseek:
      if quick { body["thinking"] = ["type": "disabled"] }
    case .claude:
      body["max_tokens"] = 4096
      if quick {
        body["thinking"] = ["type": "disabled"]
        body["output_config"] = ["effort": "low"]
      }
    }
    var request = try makeRequest(engine == .claude ? "messages" : "chat/completions")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
  }

  public func translate(_ text: String, to target: TranslateTarget) async throws -> String {
    let data: Data
    do {
      data = try await send(translateRequest(text, to: target))
    } catch AssistantError.server(400, _) where engine != .siliconflow {
      // 自己选的模型可能不认关思考的参数，去掉再试一次
      data = try await send(translateRequest(text, to: target, quick: false))
    }
    return try Self.nonEmpty(engine == .claude ? Self.claudeText(data) : Self.openAIText(data))
  }

  private static func openAIText(_ data: Data) throws -> String {
    struct Reply: Decodable {
      struct Choice: Decodable {
        struct Message: Decodable { var content: String? }
        var message: Message
      }
      var choices: [Choice]
    }
    return try JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content ?? ""
  }

  private static func claudeText(_ data: Data) throws -> String {
    struct Reply: Decodable {
      struct Block: Decodable { var type: String; var text: String? }
      var content: [Block]
      var stop_reason: String?
    }
    let reply = try JSONDecoder().decode(Reply.self, from: data)
    guard reply.stop_reason != "refusal" else { throw AssistantError.refused }
    return reply.content.filter { $0.type == "text" }.compactMap(\.text).joined()
  }

  // MARK: - 语音识别

  public func speechRequest(wav: Data, boundary: String = UUID().uuidString) throws -> URLRequest {
    var request = try makeRequest("audio/transcriptions")
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    var body = Data()
    func add(_ text: String) { body.append(Data(text.utf8)) }
    add("--\(boundary)\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n\(speechModel)\r\n")
    add("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n")
    body.append(wav)
    add("\r\n--\(boundary)--\r\n")
    request.httpBody = body
    return request
  }

  /// 去掉头尾没声音的部分，少传一点。前后各留 0.2 秒
  public static func trimmed(pcm: Data) -> Data {
    let frame = 640
    let peaks = stride(from: 0, to: pcm.count - pcm.count % frame, by: frame).map { start -> Double in
      let samples = pcm.subdata(in: pcm.startIndex + start ..< pcm.startIndex + start + frame).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
      return (samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) } / Double(samples.count)).squareRoot()
    }
    guard let loudest = peaks.max(), loudest > 0.002 else { return pcm }
    let threshold = max(loudest * 0.02, 0.001)
    guard let first = peaks.firstIndex(where: { $0 > threshold }), let last = peaks.lastIndex(where: { $0 > threshold }) else { return pcm }
    let start = max(0, first - 10) * frame, end = min(pcm.count, (last + 11) * frame)
    return pcm.subdata(in: pcm.startIndex + start ..< pcm.startIndex + end)
  }

  /// 刚开始说话时先把连接建好，说完就能直接传
  public func warmUp() {
    guard let url = URL(string: baseURL), url.scheme == "https" else { return }
    var request = URLRequest(url: url, timeoutInterval: 5)
    request.httpMethod = "HEAD"
    session.dataTask(with: request).resume()
  }

  /// 服务商提供的模型。不认识 sub_type 的服务会返回全部
  public func models(speech: Bool) async throws -> [String] {
    struct Reply: Decodable {
      struct Model: Decodable { var id: String }
      var data: [Model]
    }
    let query: String
    switch engine {
    case .local, .siliconflow: query = "?sub_type=\(speech ? "speech-to-text" : "chat")"
    case .claude: query = "?limit=1000"
    case .openai, .gemini, .deepseek: query = ""
    }
    var request = try makeRequest("models\(query)")
    request.httpMethod = "GET"
    // Gemini 列出来的带着 models/ 前缀
    return try await JSONDecoder().decode(Reply.self, from: send(request)).data
      .map { $0.id.hasPrefix("models/") ? String($0.id.dropFirst(7)) : $0.id }.sorted()
  }

  public func transcribe(wav: Data) async throws -> String {
    struct Reply: Decodable { var text: String? }
    let data = try await send(speechRequest(wav: wav))
    let text = try JSONDecoder().decode(Reply.self, from: data).text ?? ""
    return try Self.nonEmpty(Self.cleanSpeech(text))
  }

  /// SenseVoice 会在文字里夹带表示情绪和声音的小图，去掉
  public static func cleanSpeech(_ text: String) -> String {
    let marks: Set<Character> = ["🎼", "😊", "😔", "😡", "😰", "🤢", "😮", "👏", "😀", "😭", "🤧", "😷", "❓"]
    return String(text.filter { !marks.contains($0) })
  }

  /// 16 kHz 单声道 16 位 PCM 加上 WAV 文件头
  public static func wav(pcm: Data, sampleRate: Int = 16000) -> Data {
    var data = Data()
    func add(_ text: String) { data.append(Data(text.utf8)) }
    func add32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
    func add16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
    add("RIFF"); add32(36 + pcm.count); add("WAVEfmt "); add32(16)
    add16(1); add16(1); add32(sampleRate); add32(sampleRate * 2); add16(2); add16(16)
    add("data"); add32(pcm.count)
    data.append(pcm)
    return data
  }

  // MARK: - 公用

  private func makeRequest(_ path: String) throws -> URLRequest {
    guard !apiKey.isEmpty else { throw AssistantError.noKey }
    let base = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
    // 带着 Key 的请求只走加密连接
    guard let url = URL(string: "\(base)/\(path)"), url.scheme == "https", url.host != nil else { throw AssistantError.badURL }
    var request = URLRequest(url: url, timeoutInterval: 30)
    request.httpMethod = "POST"
    if engine == .claude {
      request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
      request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    } else {
      request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }
    return request
  }

  private func send(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200 ..< 300).contains(code) else {
      let json = try? JSONSerialization.jsonObject(with: data)
      // Gemini 的错误外面多包一层数组
      let reply = json as? [String: Any] ?? (json as? [[String: Any]])?.first
      let message = reply?["message"] as? String ?? (reply?["error"] as? [String: Any])?["message"] as? String ?? ""
      throw AssistantError.server(code, String(message.prefix(80)))
    }
    return data
  }

  private static func nonEmpty(_ text: String) throws -> String {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw AssistantError.empty }
    return text
  }
}
