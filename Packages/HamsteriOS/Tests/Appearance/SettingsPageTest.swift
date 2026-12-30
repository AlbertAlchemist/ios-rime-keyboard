@testable import HamsteriOS
import HamsterKit
import XCTest

@MainActor
final class SettingsPageTest: XCTestCase {
  func testEveryClientGetsTheAddressAndToken() throws {
    let url = "http://192.168.1.2:47866/mcp", token = "abc123"
    for client in MCPClient.allCases {
      let text = client.snippets(url: url, token: token).map(\.text).joined(separator: "\n")
      XCTAssertTrue(text.contains(url), client.title)
      XCTAssertTrue(text.contains("Bearer \(token)"), client.title)
    }
  }

  func testJSONSnippetsAreValid() throws {
    for (client, root, key) in [(MCPClient.antigravity, "mcpServers", "serverUrl"), (MCPClient.cursor, "mcpServers", "url"), (MCPClient.vscode, "servers", "url")] {
      let text = try XCTUnwrap(client.snippets(url: "http://1.2.3.4:47866/mcp", token: "abc").last?.text)
      let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [String: Any]]])
      let server = try XCTUnwrap(whole[root]?["yang"])
      XCTAssertEqual(server[key] as? String, "http://1.2.3.4:47866/mcp")
      XCTAssertEqual((server["headers"] as? [String: String])?["Authorization"], "Bearer abc")
    }
  }

  /// 快捷按钮靠「第一组是不是按钮」来判断有没有加过，首页第一组不能是按钮
  func testHomeStartsWithPages() {
    let sections = HamsterAppDependencyContainer.shared.settingsViewModel.sections
    XCTAssertTrue(sections.flatMap(\.items).filter { $0.type != .button }.allSatisfy { $0.icon != nil && $0.navigationAction != nil })
    XCTAssertEqual(sections.last?.items.last?.text, "关于")
  }

  func testMCPCanChangeAppearance() throws {
    let old = AppearanceMode.current
    defer { AppearanceMode.current = old }
    try MCPService.change(["appearanceMode": "dark"])
    XCTAssertEqual(AppearanceMode.current, .dark)
    XCTAssertThrowsError(try MCPService.change(["appearanceMode": "blue"]))
    XCTAssertEqual(AppearanceMode.current, .dark)
  }
}
