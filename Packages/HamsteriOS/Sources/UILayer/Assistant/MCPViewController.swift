//
//  MCPViewController.swift
//
//  MCP 的设置页：开关、地址和令牌。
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
  @State private var copied = ""
  @State private var asksRenew = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Form {
      Section {
        Toggle("MCP 服务", isOn: $isEnabled)
          .onChange(of: isEnabled) {
            AssistantSettings.mcpEnabled = $0
            addresses = MCPServer.addresses()
            service.refresh()
          }
        if let problem = service.problem { Text("没能打开：\(problem)").foregroundColor(.red) }
      } footer: {
        Text("打开后，电脑上的 AI 可以直接改这个输入法：词库、方案、布局、外观和各项设置，还能部署和试打。App 要开在前台才连得上，切走或锁屏就断开。")
      }

      if isEnabled {
        Section {
          ForEach(addresses, id: \.self) { address in
            copyRow("http://\(address):\(MCPService.port)/mcp", value: "http://\(address):\(MCPService.port)/mcp")
          }
          if addresses.isEmpty { Text("没有连上网络").foregroundColor(.secondary) }
          copyRow("复制令牌", value: AssistantSettings.mcpToken)
          if let address = addresses.first {
            copyRow("复制 Claude Code 的添加命令", value: "claude mcp add --transport http yang http://\(address):\(MCPService.port)/mcp --header \"Authorization: Bearer \(AssistantSettings.mcpToken)\"")
          }
        } header: {
          Text("连接")
        } footer: {
          Text("点一下复制。手机和电脑要在同一个网络里，或都连着 Tailscale。令牌相当于密码，不要发给别人。连接没有加密，公共 Wi-Fi 上请走 Tailscale。")
        }

        Section {
          Toggle("打字记录和剪贴板", isOn: $allowsPersonalData)
            .onChange(of: allowsPersonalData) { AssistantSettings.mcpAllowsPersonalData = $0 }
        } footer: {
          Text("允许读写用户词库、打字习惯和剪贴板历史。里面可能有你打过的私人内容，需要时再开。")
        }

        Section {
          Button("换一个令牌", role: .destructive) { asksRenew = true }
        } footer: {
          Text("换了以后，之前连过的电脑要重新添加。")
        }

        if !service.calls.isEmpty {
          Section("最近的操作") {
            ForEach(Array(service.calls.enumerated()), id: \.offset) { Text($0.element).font(.footnote.monospaced()) }
          }
        }
      }
    }
    .onChange(of: scenePhase) { _ in addresses = MCPServer.addresses() }
    .confirmationDialog("换掉令牌？", isPresented: $asksRenew, titleVisibility: .visible) {
      Button("换掉", role: .destructive) {
        AssistantSettings.renewMCPToken()
        copied = ""
      }
    }
  }

  private func copyRow(_ title: String, value: String) -> some View {
    Button {
      UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [.localOnly: false, .expirationDate: Date().addingTimeInterval(300)])
      copied = title
    } label: {
      HStack {
        Text(title).font(title.hasPrefix("http") ? .callout.monospaced() : .body)
        Spacer()
        Image(systemName: copied == title ? "checkmark" : "doc.on.doc").foregroundColor(.secondary)
      }
    }
  }
}
