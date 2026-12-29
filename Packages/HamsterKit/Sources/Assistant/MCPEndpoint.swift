//
//  MCPEndpoint.swift
//
//  MCP 的消息处理（JSON-RPC），不管网络怎么收发。
//

import Foundation

public struct MCPError: LocalizedError {
  public var errorDescription: String?
  public init(_ message: String) { errorDescription = message }
}

public enum MCPContent {
  case text(String)
  /// PNG
  case image(Data)

  var listing: [String: Any] {
    switch self {
    case .text(let text): return ["type": "text", "text": text]
    case .image(let data): return ["type": "image", "data": data.base64EncodedString(), "mimeType": "image/png"]
    }
  }
}

public struct MCPTool {
  public typealias Arguments = [String: Any]

  var name: String
  var description: String
  var properties: [String: Any]
  var required: [String]
  var isReadOnly: Bool
  var run: (Arguments) async throws -> [MCPContent]

  /// 参数写成「名字: 说明」，名字后加 ? 表示可选，加 #、! 表示数字、开关，加 * 表示对象
  public init(_ name: String, _ description: String, _ parameters: KeyValuePairs<String, String> = [:], isReadOnly: Bool = false, run: @escaping (Arguments) async throws -> String) {
    self.init(name, description, parameters, isReadOnly: isReadOnly, content: { [.text(try await run($0))] })
  }

  /// 要返回图片时用这个
  public init(_ name: String, _ description: String, _ parameters: KeyValuePairs<String, String> = [:], isReadOnly: Bool = false, content: @escaping (Arguments) async throws -> [MCPContent]) {
    self.name = name
    self.description = description
    self.isReadOnly = isReadOnly
    run = content
    properties = [:]
    required = []
    for (key, text) in parameters {
      let name = String(key.prefix { $0.isLetter || $0 == "_" })
      let type = key.contains("#") ? "integer" : key.contains("!") ? "boolean" : key.contains("*") ? "object" : "string"
      properties[name] = ["type": type, "description": text]
      if !key.contains("?") { required.append(name) }
    }
  }

  var listing: [String: Any] {
    [
      "name": name,
      "description": description,
      "inputSchema": ["type": "object", "properties": properties, "required": required],
      "annotations": ["readOnlyHint": isReadOnly],
    ]
  }
}

public extension MCPTool.Arguments {
  func text(_ key: String) throws -> String {
    guard let value = self[key] as? String else { throw MCPError("缺少参数 \(key)") }
    return value
  }
}

public final class MCPEndpoint {
  private static let versions = ["2025-06-18", "2025-03-26", "2024-11-05"]
  private let tools: [MCPTool]
  /// 每次调用工具时通知，界面上显示用
  public var onCall: (String) -> Void = { _ in }

  public init(tools: [MCPTool]) { self.tools = tools }

  /// 处理一条或一批消息；都不需要回复时返回 nil
  public func handle(_ body: Data) async -> Data? {
    guard let message = try? JSONSerialization.jsonObject(with: body) else {
      return encode(failure(NSNull(), -32700, "不是有效的 JSON"))
    }
    if let batch = message as? [Any] {
      guard !batch.isEmpty else { return encode(failure(NSNull(), -32600, "空的请求")) }
      var replies: [[String: Any]] = []
      for item in batch {
        if let reply = await reply(to: item) { replies.append(reply) }
      }
      return replies.isEmpty ? nil : encode(replies)
    }
    return await reply(to: message).flatMap(encode)
  }

  private func reply(to message: Any) async -> [String: Any]? {
    guard let message = message as? [String: Any], let method = message["method"] as? String else {
      return failure(NSNull(), -32600, "请求格式不对")
    }
    // 没有编号的是通知，不回复
    guard let id = message["id"] else { return nil }
    let parameters = message["params"] as? [String: Any] ?? [:]
    switch method {
    case "initialize":
      let wanted = parameters["protocolVersion"] as? String ?? ""
      return success(id, [
        "protocolVersion": Self.versions.contains(wanted) ? wanted : Self.versions[0],
        "capabilities": ["tools": [String: Any]()],
        "serverInfo": ["name": "yang-keyboard", "title": "阳", "version": "1.0"],
        "instructions": "管理手机上的「阳」输入法。改词库或方案文件后要调用 deploy 才生效；皮肤、字体、外观、按钮和开关马上生效，正开着的键盘也会变。做皮肤先看 get_skin_format，改完用 preview_keyboard 看效果。覆盖或删除文件前会自动备份到 backup。",
      ])
    case "ping": return success(id, [String: Any]())
    case "tools/list": return success(id, ["tools": tools.map(\.listing)])
    case "tools/call":
      guard let name = parameters["name"] as? String, let tool = tools.first(where: { $0.name == name }) else {
        return failure(id, -32602, "没有这个工具")
      }
      onCall(name)
      do {
        let content = try await tool.run(parameters["arguments"] as? [String: Any] ?? [:])
        return success(id, ["content": content.map(\.listing), "isError": false])
      } catch {
        return success(id, ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
      }
    default: return failure(id, -32601, "不支持 \(method)")
    }
  }

  private func success(_ id: Any, _ result: [String: Any]) -> [String: Any] { ["jsonrpc": "2.0", "id": id, "result": result] }
  private func failure(_ id: Any, _ code: Int, _ message: String) -> [String: Any] {
    ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
  }

  private func encode(_ value: Any) -> Data? { try? JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes]) }
}
