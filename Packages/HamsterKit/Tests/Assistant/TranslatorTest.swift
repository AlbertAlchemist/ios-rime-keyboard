@testable import HamsterKit
import XCTest

final class TranslatorTest: XCTestCase {
  override func tearDown() { Stub.replies = []; Stub.requests = [] }

  // MARK: 走哪一家

  private func route(_ engine: TranslateEngine, hasBackup: Bool = false, local: @escaping () throws -> String = { "本地" }) async throws -> String {
    try await Translator.translate("你好", to: .english, engine: engine, hasBackup: { hasBackup }, local: { _, _ in try local() }, online: { $0.rawValue })
  }

  func testRouting() async throws {
    let ready = try await route(.local, hasBackup: true)
    XCTAssertEqual(ready, "本地")
    for engine in TranslateEngine.online {
      let used = try await route(engine) { XCTFail("选了在线的不该走本地"); return "" }
      XCTAssertEqual(used, engine.rawValue)
    }
  }

  func testLocalFallsBackOnlyToSiliconFlow() async throws {
    let used = try await route(.local, hasBackup: true) { throw AssistantError.noLocalPack }
    XCTAssertEqual(used, "siliconflow")
    do {
      _ = try await route(.local) { throw AssistantError.noLocalPack }
      XCTFail("没有 Key 应该报错")
    } catch { XCTAssertEqual(error.localizedDescription, "还没下载离线语言包，去 App 里点一下下载") }
    do {
      _ = try await route(.local, hasBackup: true) { throw CancellationError() }
      XCTFail("继续打字时作废的不该再上网")
    } catch { XCTAssertTrue(error is CancellationError) }
  }

  func testSourceLanguage() async throws {
    XCTAssertEqual("今天开会".sourceLanguage, .chinese)
    XCTAssertEqual("帮我 review 一下".sourceLanguage, .chinese)
    XCTAssertEqual("今日は会議です".sourceLanguage, .japanese)
    XCTAssertEqual("See you".sourceLanguage, .english)
    let same = try await LocalTranslator.translate("今天开会", to: .chinese)
    XCTAssertEqual(same, "今天开会", "同一种语言不用译")
  }

  // MARK: 设置

  func testKeysAndModelsAreSeparate() {
    XCTAssertEqual(AssistantSettings.keyAccount(.siliconflow), "apiKey", "老用户的 Key 要接着能用")
    XCTAssertEqual(Set(TranslateEngine.online.map(AssistantSettings.keyAccount)).count, 5)
    // 默认参数仍是硅基流动，语音识别靠它
    let speech = AssistantClient()
    XCTAssertEqual(speech.engine, .siliconflow)
    XCTAssertEqual(speech.baseURL, AssistantSettings.baseURL)
    let model = AssistantSettings.translateModel
    AssistantSettings.setTranslateModel("x", for: .openai)
    defer { AssistantSettings.setTranslateModel("", for: .openai) }
    XCTAssertEqual(AssistantSettings.translateModel(for: .openai), "x")
    XCTAssertEqual(AssistantSettings.translateModel, model)
    XCTAssertEqual(AssistantSettings.translateModel(for: .siliconflow), model)
  }

  // MARK: 请求

  private func request(_ engine: TranslateEngine, model: String? = nil, quick: Bool = true) throws -> (URLRequest, [String: Any]) {
    let request = try AssistantClient(engine: engine, apiKey: "k", translateModel: model ?? engine.defaultModel).translateRequest("你好", to: .english, quick: quick)
    return (request, try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]))
  }

  func testOpenAIStyleRequests() throws {
    let urls: [TranslateEngine: String] = [
      .openai: "https://api.openai.com/v1/chat/completions",
      .gemini: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
      .deepseek: "https://api.deepseek.com/chat/completions",
    ]
    for (engine, url) in urls {
      let (request, body) = try request(engine)
      XCTAssertEqual(request.url?.absoluteString, url)
      XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer k")
      XCTAssertNil(body["temperature"])
      XCTAssertEqual(body["model"] as? String, engine.defaultModel)
    }
    XCTAssertEqual(try request(.openai).1["reasoning_effort"] as? String, "none")
    XCTAssertEqual(try request(.gemini).1["reasoning_effort"] as? String, "none")
    XCTAssertEqual(try request(.gemini, model: "gemini-3.1-flash-lite").1["reasoning_effort"] as? String, "low")
    XCTAssertEqual(try request(.deepseek).1["thinking"] as? [String: String], ["type": "disabled"])
    XCTAssertNil(try request(.openai, quick: false).1["reasoning_effort"])
  }

  func testClaudeRequest() throws {
    let (request, body) = try request(.claude)
    XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
    XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "k")
    XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
    XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    XCTAssertEqual(Set(body.keys), ["model", "max_tokens", "messages", "thinking", "output_config"])
    XCTAssertEqual(body["thinking"] as? [String: String], ["type": "disabled"])
    XCTAssertEqual(body["output_config"] as? [String: String], ["effort": "low"])
  }

  // MARK: 回应

  private func client(_ engine: TranslateEngine, _ replies: (Int, String)...) -> AssistantClient {
    Stub.replies = replies
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [Stub.self]
    var client = AssistantClient(engine: engine, apiKey: "k")
    client.session = URLSession(configuration: configuration)
    return client
  }

  func testClaudeReply() async throws {
    let text = try await client(.claude, (200, #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Hel"},{"type":"text","text":"lo"}],"stop_reason":"end_turn"}"#)).translate("你好", to: .english)
    XCTAssertEqual(text, "Hello")
    do {
      _ = try await client(.claude, (200, #"{"content":[],"stop_reason":"refusal"}"#)).translate("你好", to: .english)
      XCTFail("拒绝要报错")
    } catch AssistantError.refused {}
  }

  func testRetriesWithoutThinkingSwitch() async throws {
    let good = #"{"choices":[{"message":{"content":"Hello"}}]}"#
    let text = try await client(.openai, (400, "{}"), (200, good)).translate("你好", to: .english)
    XCTAssertEqual(text, "Hello")
    XCTAssertEqual(Stub.requests.count, 2)
    // 硅基流动照旧，不重试
    Stub.requests = []
    do {
      _ = try await client(.siliconflow, (400, #"{"message":"坏"}"#), (200, good)).translate("你好", to: .english)
      XCTFail("应该报错")
    } catch AssistantError.server(400, "坏") {}
    XCTAssertEqual(Stub.requests.count, 1)
  }

  func testGeminiErrorAndModelNames() async throws {
    do {
      _ = try await client(.gemini, (404, #"[{"error":{"message":"no longer available"}}]"#)).translate("你好", to: .english)
      XCTFail("应该报错")
    } catch AssistantError.server(404, "no longer available") {}
    let models = try await client(.gemini, (200, #"{"data":[{"id":"models/gemini-b"},{"id":"models/gemini-a"}]}"#)).models(speech: false)
    XCTAssertEqual(models, ["gemini-a", "gemini-b"])
  }
}

/// 不上网，按顺序给出准备好的回应
private final class Stub: URLProtocol {
  static var replies: [(Int, String)] = []
  static var requests: [URLRequest] = []

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    Self.requests.append(request)
    let (code, body) = Self.replies.removeFirst()
    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
}
