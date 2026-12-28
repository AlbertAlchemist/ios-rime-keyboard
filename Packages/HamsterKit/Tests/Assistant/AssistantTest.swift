@testable import HamsterKit
import XCTest

final class AssistantTest: XCTestCase {
  func testTranslateTarget() {
    XCTAssertEqual(TranslateTarget.auto.resolved(for: "今天开会"), .english)
    XCTAssertEqual(TranslateTarget.auto.resolved(for: "See you"), .chinese)
    XCTAssertEqual(TranslateTarget.auto.resolved(for: "今日は会議です"), .chinese)
    XCTAssertEqual(TranslateTarget.japanese.resolved(for: "今天开会"), .japanese)
  }

  func testTranslateRequest() throws {
    let client = AssistantClient(baseURL: "https://example.com/v1/", apiKey: "k", translateModel: "m", speechModel: "s")
    let request = try client.translateRequest("你好\"\n", to: .auto)
    XCTAssertEqual(request.url?.absoluteString, "https://example.com/v1/chat/completions")
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer k")
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    let message = try XCTUnwrap((body["messages"] as? [[String: String]])?.first)
    XCTAssertEqual(message["content"], "把下面的文本翻译成英文，不要额外解释。\n\n你好\"\n")
  }

  func testRefusesPlainHTTPAndMissingKey() {
    XCTAssertThrowsError(try AssistantClient(baseURL: "http://example.com/v1", apiKey: "k", translateModel: "m", speechModel: "s").translateRequest("a", to: .auto))
    XCTAssertThrowsError(try AssistantClient(baseURL: "https://example.com/v1", apiKey: "", translateModel: "m", speechModel: "s").translateRequest("a", to: .auto))
  }

  func testSpeechRequest() throws {
    let client = AssistantClient(baseURL: "https://example.com/v1", apiKey: "k", translateModel: "m", speechModel: "s")
    let wav = AssistantClient.wav(pcm: Data(repeating: 1, count: 320))
    XCTAssertEqual(wav.count, 364)
    XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
    let request = try client.speechRequest(wav: wav, boundary: "B")
    let body = try XCTUnwrap(request.httpBody)
    XCTAssertNotNil(body.range(of: wav))
    XCTAssertTrue(body.suffix(9) == Data("\r\n--B--\r\n".utf8).suffix(9))
    XCTAssertEqual(AssistantClient.cleanSpeech("今天天气不错。😊"), "今天天气不错。")
  }

  func testTraditional() {
    XCTAssertEqual("汉语输入".traditionalChinese, "漢語輸入")
  }

  func testClipboardHistory() {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    var history = ClipboardHistory(file: file)
    history.add("a"); history.add("b"); history.add("a"); history.add("  "); history.add(String(repeating: "x", count: 5001))
    XCTAssertEqual(history.items, ["a", "b"])
    XCTAssertEqual(ClipboardHistory(file: file).items, ["a", "b"])
    (0 ..< 60).forEach { history.add("\($0)") }
    XCTAssertEqual(history.items.count, 50)
    history.removeAll()
    XCTAssertEqual(ClipboardHistory(file: file).items, [])
  }
}
