//
//  MCPViewController.swift
//
//  MCP 的设置页：开关，把它加进各个 AI 工具的写法，权限和令牌。
//

import HamsterFileServer
import HamsterKit
import SwiftUI
import UIKit

final class MCPViewController: UIHostingController<MCPView> {
  init() {
    super.init(rootView: MCPView(service: .shared))
    title = "MCP"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  // 停在这一页时不自动锁屏，锁屏后电脑就连不上了
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    UIApplication.shared.isIdleTimerDisabled = true
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    UIApplication.shared.isIdleTimerDisabled = false
  }
}

struct MCPView: View {
  @ObservedObject var service: MCPService
  @State private var isEnabled = AssistantSettings.mcpEnabled
  @State private var allowsPersonalData = AssistantSettings.mcpAllowsPersonalData
  @State private var addresses = MCPServer.addresses()
  @State private var address = ""
  @State private var asksRenew = false
  @Environment(\.scenePhase) private var scenePhase

  private var url: String { "http://\(address):\(MCPService.port)/mcp" }

  var body: some View {
    List {
      Section {
        Toggle("MCP", isOn: $isEnabled)
          .onChange(of: isEnabled) {
            AssistantSettings.mcpEnabled = $0
            findAddresses()
            service.refresh()
          }
        if isEnabled { addressRow }
        if let problem = service.problem { Text("没能打开：\(problem)").foregroundColor(.red) }
      } footer: {
        if isEnabled { Text("连接时要让本 App 开在前台。") }
      }

      if isEnabled {
        if !address.isEmpty {
          Section {
            ForEach(MCPClient.allCases) { client in
              NavigationLink(client.title) { MCPClientView(client: client, url: url) }
            }
          } header: {
            Text("连接到")
          } footer: {
            Text("令牌等同密码。连接不加密，不要在公共 Wi‑Fi 上用。")
          }
        }

        Section {
          Toggle("打字记录和剪贴板", isOn: $allowsPersonalData)
            .onChange(of: allowsPersonalData) { AssistantSettings.mcpAllowsPersonalData = $0 }
        } footer: {
          Text("打开后，连上的电脑能读到你打过和复制过的内容。")
        }
      }

      Section {
        if isEnabled { NavigationLink("最近的操作") { MCPCallsView(service: service) } }
        PageRow(title: "联网调试", page: .liveStyle)
      }

      if isEnabled {
        Section { Button("换一个令牌", role: .destructive) { asksRenew = true } }
      }
    }
    .onAppear(perform: findAddresses)
    .onChange(of: scenePhase) { _ in findAddresses() }
    .confirmationDialog("换掉令牌？", isPresented: $asksRenew, titleVisibility: .visible) {
      Button("换掉", role: .destructive) { AssistantSettings.renewMCPToken() }
    } message: {
      Text("所有已连接的电脑都要重新设置。")
    }
  }

  @ViewBuilder private var addressRow: some View {
    if addresses.count > 1 {
      Picker("地址", selection: $address) { ForEach(addresses, id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu)
    } else {
      HStack {
        Text("地址")
        Spacer()
        Text(address.isEmpty ? "未连接 Wi‑Fi" : address).foregroundColor(.secondary)
      }
    }
  }

  private func findAddresses() {
    addresses = MCPServer.addresses()
    if !addresses.contains(address) { address = addresses.first ?? "" }
  }
}

/// 能连进来的 AI 工具，各有各的写法
enum MCPClient: String, CaseIterable, Identifiable {
  case claude, codex, antigravity, cursor, vscode, other

  var id: String { rawValue }

  var title: String {
    switch self {
    case .claude: return "Claude Code"
    case .codex: return "Codex"
    case .antigravity: return "Antigravity"
    case .cursor: return "Cursor"
    case .vscode: return "VS Code"
    case .other: return "其他"
    }
  }

  /// 一段可以直接粘贴的内容
  struct Snippet: Identifiable {
    /// 粘到哪里
    var place: String
    var text: String
    var note = ""
    var id: String { place }
  }

  func snippets(url: String, token: String) -> [Snippet] {
    let header = "Authorization: Bearer \(token)", only = "已有内容时，只加入 yang 这一项。"
    switch self {
    case .claude:
      return [Snippet(place: "终端", text: "claude mcp add --transport http --scope user yang \(url) --header \"\(header)\"")]
    case .codex:
      return [Snippet(place: "~/.codex/config.toml", text: "[mcp_servers.yang]\nurl = \"\(url)\"\nhttp_headers = { Authorization = \"Bearer \(token)\" }", note: "加在文件最后。")]
    case .antigravity:
      return [
        Snippet(place: "终端", text: "agy mcp add --header \"\(header)\" yang \(url)"),
        Snippet(place: "~/.gemini/config/mcp_config.json", text: json("mcpServers", ["\"serverUrl\": \"\(url)\""], token), note: only),
      ]
    case .cursor:
      return [Snippet(place: "~/.cursor/mcp.json", text: json("mcpServers", ["\"url\": \"\(url)\""], token), note: only)]
    case .vscode:
      return [Snippet(place: "MCP: Open User Configuration", text: json("servers", ["\"type\": \"http\"", "\"url\": \"\(url)\""], token), note: only)]
    case .other:
      return [Snippet(place: "地址", text: url), Snippet(place: "令牌", text: token), Snippet(place: "请求头", text: header)]
    }
  }

  private func json(_ root: String, _ lines: [String], _ token: String) -> String {
    let body = (lines + ["\"headers\": { \"Authorization\": \"Bearer \(token)\" }"]).map { "      " + $0 }.joined(separator: ",\n")
    return "{\n  \"\(root)\": {\n    \"yang\": {\n\(body)\n    }\n  }\n}"
  }
}

private struct MCPClientView: View {
  let client: MCPClient
  let url: String
  @State private var copied = ""

  var body: some View {
    // 画面上不显示令牌，复制出去的是完整的
    let hidden = client.snippets(url: url, token: "••••••••"), whole = client.snippets(url: url, token: AssistantSettings.mcpToken)
    List {
      ForEach(hidden.indices, id: \.self) { index in
        let shown = hidden[index], full = whole[index]
        Section {
          Button { copy(full) } label: {
            HStack(alignment: .top) {
              Text(shown.text).font(.footnote.monospaced()).foregroundColor(.primary).multilineTextAlignment(.leading)
              Spacer()
              Image(systemName: copied == full.id ? "checkmark" : "doc.on.doc")
            }
            .contentShape(Rectangle())
          }
          .accessibilityLabel("复制\(shown.place)")
        } header: {
          Text(shown.place).textCase(nil)
        } footer: {
          if !shown.note.isEmpty { Text(shown.note) }
        }
      }
    }
    .navigationTitle(client.title)
    .navigationBarTitleDisplayMode(.inline)
  }

  private func copy(_ snippet: MCPClient.Snippet) {
    // 里面有令牌，五分钟后从剪贴板消失
    UIPasteboard.general.setItems([["public.utf8-plain-text": snippet.text]], options: [.localOnly: false, .expirationDate: Date().addingTimeInterval(300)])
    copied = snippet.id
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 1_000_000_000)
      if copied == snippet.id { copied = "" }
    }
  }
}

private struct MCPCallsView: View {
  @ObservedObject var service: MCPService

  var body: some View {
    List {
      if service.calls.isEmpty { Text("还没有").foregroundColor(.secondary) }
      ForEach(Array(service.calls.enumerated()), id: \.offset) { Text($0.element).font(.footnote.monospaced()) }
    }
    .navigationTitle("最近的操作")
    .navigationBarTitleDisplayMode(.inline)
  }
}
