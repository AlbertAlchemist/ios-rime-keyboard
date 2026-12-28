//
//  MCPServer.swift
//
//  把 MCP 消息接到 HTTP 上：POST /mcp，要带令牌。App 退到后台时自动停，回来再开。
//

import Foundation
import GCDWebServers

public final class MCPServer {
  private let server = GCDWebServer()
  public let port: UInt

  public init(port: UInt, token: @escaping () -> String, handle: @escaping (Data) async -> Data?) {
    self.port = port
    server.addHandler(forMethod: "POST", path: "/mcp", request: GCDWebServerDataRequest.self) { request, completion in
      // 网页脚本发来的请求都带 Origin，一律不接
      guard request.headers["Origin"] == nil else { return completion(GCDWebServerResponse(statusCode: 403)) }
      guard Self.matches(request.headers["Authorization"], token: token()) else {
        let response = GCDWebServerResponse(statusCode: 401)
        response.setValue("Bearer", forAdditionalHeader: "WWW-Authenticate")
        return completion(response)
      }
      let body = (request as? GCDWebServerDataRequest)?.data ?? Data()
      Task {
        guard let reply = await handle(body) else { return completion(GCDWebServerResponse(statusCode: 202)) }
        completion(GCDWebServerDataResponse(data: reply, contentType: "application/json"))
      }
    }
    // 不提供服务器主动推送
    for method in ["GET", "DELETE"] {
      server.addHandler(forMethod: method, path: "/mcp", request: GCDWebServerRequest.self) { _ in GCDWebServerResponse(statusCode: 405) }
    }
  }

  /// 逐字节比完再下结论，不让人从用时猜令牌
  static func matches(_ header: String?, token: String) -> Bool {
    let expected = Array("Bearer \(token)".utf8), given = Array((header ?? "").utf8)
    guard !token.isEmpty, expected.count == given.count else { return false }
    return zip(expected, given).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }

  public var isRunning: Bool { server.isRunning }

  public func start() throws {
    guard !server.isRunning else { return }
    try server.start(options: [GCDWebServerOption_Port: port, GCDWebServerOption_ServerName: "yang"])
  }

  public func stop() {
    if server.isRunning { server.stop() }
  }

  /// 手机现在的地址：Wi-Fi，以及 Tailscale 一类的虚拟网卡
  public static func addresses() -> [String] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return [] }
    defer { freeifaddrs(list) }
    var result: [String] = []
    for item in sequence(first: list, next: { $0?.pointee.ifa_next }) {
      guard let entry = item?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
      let name = String(cString: entry.ifa_name)
      guard name.hasPrefix("en") || name.hasPrefix("utun") || name.hasPrefix("bridge") else { continue }
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
      let text = String(cString: host)
      if !text.hasPrefix("169.254"), !result.contains(text) { result.append(text) }
    }
    return result
  }
}
