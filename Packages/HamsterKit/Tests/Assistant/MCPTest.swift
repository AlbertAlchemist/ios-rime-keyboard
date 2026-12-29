@testable import HamsterKit
import XCTest

final class MCPTest: XCTestCase {
  private var folder: URL!
  private var allowsPersonalData = false

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("MCP-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("rime/cn_dicts"), withIntermediateDirectories: true)
    try "旧内容\n第二行".write(to: folder.appendingPathComponent("rime/a.yaml"), atomically: true, encoding: .utf8)
    try "私人".write(to: folder.appendingPathComponent("rime/habit.txt"), atomically: true, encoding: .utf8)
    try "外面".write(to: folder.appendingPathComponent("outside.txt"), atomically: true, encoding: .utf8)
  }

  override func tearDown() { try? FileManager.default.removeItem(at: folder) }

  private lazy var endpoint = MCPEndpoint(tools: MCPFiles(
    roots: ["rime": folder.appendingPathComponent("rime")],
    backup: folder.appendingPathComponent("backup"),
    allowsPersonalData: { [unowned self] in self.allowsPersonalData }
  ).tools)

  private func send(_ method: String, _ parameters: [String: Any] = [:]) async throws -> [String: Any] {
    let body = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": method, "params": parameters])
    let reply = await endpoint.handle(body)
    return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(reply)) as? [String: Any])
  }

  private func result(_ method: String, _ parameters: [String: Any] = [:]) async throws -> [String: Any] {
    let reply = try await send(method, parameters)
    return try XCTUnwrap(reply["result"] as? [String: Any])
  }

  private func call(_ name: String, _ arguments: [String: Any]) async throws -> (text: String, failed: Bool) {
    let result = try await self.result("tools/call", ["name": name, "arguments": arguments])
    let content = try XCTUnwrap((result["content"] as? [[String: Any]])?.first?["text"] as? String)
    return (content, result["isError"] as? Bool ?? true)
  }

  func testProtocol() async throws {
    let start = try await result("initialize", ["protocolVersion": "2025-03-26"])
    XCTAssertEqual(start["protocolVersion"] as? String, "2025-03-26")
    let list = try await result("tools/list")
    let read = try XCTUnwrap((list["tools"] as? [[String: Any]])?.first { $0["name"] as? String == "read_file" })
    XCTAssertEqual((read["inputSchema"] as? [String: Any])?["required"] as? [String], ["path"])
    let unknown = try await send("nope")
    XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32601)
    // 通知不回复
    let silent = await endpoint.handle(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
    XCTAssertNil(silent)
    let broken = await endpoint.handle(Data("{".utf8))
    XCTAssertNotNil(broken)
  }

  func testImagesAndChangeNotices() async throws {
    let endpoint = MCPEndpoint(tools: [MCPTool("draw", "画图", content: { _ in [.image(Data([1, 2, 3])), .text("好了")] })])
    let reply = await endpoint.handle(Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"draw"}}"#.utf8))
    let message = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(reply)) as? [String: Any])
    let content = try XCTUnwrap((message["result"] as? [String: Any])?["content"] as? [[String: String]])
    XCTAssertEqual(content, [["type": "image", "data": "AQID", "mimeType": "image/png"], ["type": "text", "text": "好了"]])

    var changed: [String] = []
    let files = MCPFiles(roots: ["rime": folder.appendingPathComponent("rime")], backup: folder.appendingPathComponent("backup"), allowsPersonalData: { false }, onChange: { changed.append($0) }).tools
    func run(_ name: String, _ arguments: [String: Any]) async throws { _ = try await files.first { $0.name == name }!.run(arguments) }
    try await run("read_file", ["path": "rime/a.yaml"])
    XCTAssertEqual(changed, [])
    try await run("write_file", ["path": "rime/b.yaml", "content": "1"])
    try await run("move_file", ["from": "rime/b.yaml", "to": "rime/c.yaml"])
    try await run("delete_file", ["path": "rime/c.yaml"])
    XCTAssertEqual(changed, ["rime/b.yaml", "rime/b.yaml", "rime/c.yaml", "rime/c.yaml"])
  }

  func testFiles() async throws {
    let first = try await call("read_file", ["path": "rime/a.yaml", "offset": 2])
    XCTAssertTrue(first.text.hasSuffix("第二行"))
    // 覆盖前备份，能恢复
    let written = try await call("write_file", ["path": "rime/a.yaml", "content": "新内容"])
    XCTAssertFalse(written.failed)
    let saved = try XCTUnwrap(written.text.components(separatedBy: "原来的在 ").last)
    let restored = try await call("move_file", ["from": saved, "to": "rime/a.yaml", "copy": true])
    XCTAssertFalse(restored.failed)
    XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("rime/a.yaml"), encoding: .utf8), "旧内容\n第二行")
    let edited = try await call("edit_file", ["path": "rime/a.yaml", "old": "第二行", "new": "改过"])
    XCTAssertFalse(edited.failed)
    let found = try await call("search_files", ["path": "rime", "text": "改过"])
    XCTAssertEqual(found.text, "a.yaml:2: 改过")
    let deleted = try await call("delete_file", ["path": "rime/a.yaml"])
    XCTAssertTrue(deleted.text.contains("backup/"))
  }

  func testFileLimits() async throws {
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("rime/link"), withDestinationURL: folder)
    for path in ["rime/../outside.txt", "rime/link/outside.txt", "/etc/hosts", "outside.txt", "rime/habit.txt", "rime/lua/en_habit.txt"] {
      let result = try await call("read_file", ["path": path])
      XCTAssertTrue(result.failed, path)
    }
    for path in ["rime", "backup"] {
      let result = try await call("delete_file", ["path": path])
      XCTAssertTrue(result.failed, path)
    }
    let hidden = try await call("list_files", ["path": "rime"])
    XCTAssertFalse(hidden.text.contains("habit"))
    allowsPersonalData = true
    let shown = try await call("read_file", ["path": "rime/habit.txt"])
    XCTAssertEqual(shown.text, "私人")
  }

  func testPinyinModel() {
    XCTAssertGreaterThan(PinyinModel.score("nihao"), 0)
    XCTAssertGreaterThan(PinyinModel.score("nih"), 0)
    XCTAssertEqual(PinyinModel.score("nihs"), 0)
    XCTAssertGreaterThan(PinyinModel.score("xi'an"), 0)
    let next = PinyinModel.next(after: "nih")
    XCTAssertGreaterThan(next["a"] ?? 0, next["s"] ?? 0)
    XCTAssertEqual(next.values.reduce(0, +), 1, accuracy: 0.001)
  }

  func testTrimSilence() {
    let loud = Data((0 ..< 16000).flatMap { _ in [UInt8(0), UInt8(0x20)] })
    let audio = Data(count: 64000) + loud + Data(count: 64000)
    let trimmed = AssistantClient.trimmed(pcm: audio)
    XCTAssertEqual(trimmed.count, loud.count + 12800, accuracy: 1300)
    XCTAssertEqual(AssistantClient.trimmed(pcm: Data(count: 3200)).count, 3200)
  }
}
