//
//  LiveStyleViewController.swift
//
//  联网调试的设置页。
//

import HamsterKeyboardKit
import SwiftUI
import UIKit

final class LiveStyleViewController: UIHostingController<LiveStyleView> {
  init() {
    super.init(rootView: LiveStyleView())
    title = "联网调试"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct LiveStyleView: View {
  @State private var isEnabled = LiveStyle.isEnabled
  @State private var address = LiveStyle.address
  @State private var hasSaved = LiveStyle.saved != nil
  @State private var message = ""
  @State private var isTesting = false
  @State private var asksToReset = false

  var body: some View {
    List {
      Section {
        Toggle("联网调试", isOn: $isEnabled)
          .onChange(of: isEnabled) { LiveStyle.isEnabled = $0 }
        if isEnabled {
          TextField("电脑名.local 或 IP", text: $address)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .onChange(of: address) { LiveStyle.address = $0 }
          Button(isTesting ? "连接中…" : "测试连接", action: test).disabled(isTesting || address.isEmpty)
          if !message.isEmpty { Text(message).foregroundColor(.secondary) }
        }
      } footer: {
        Text("打开后，键盘一直从这台电脑读取样式。")
      }

      if hasSaved {
        Section { Button("恢复自带样式", role: .destructive) { asksToReset = true } }
      }
    }
    .confirmationDialog("恢复自带样式？", isPresented: $asksToReset, titleVisibility: .visible) {
      Button("恢复", role: .destructive) {
        LiveStyle.saved = nil
        hasSaved = false
        message = ""
      }
    }
  }

  private func test() {
    isTesting = true
    message = ""
    Task { @MainActor in
      do {
        message = try await LiveStyle.refresh() ? "已连上，拿到了新样式" : "已连上，样式没有变化"
      } catch {
        message = "没连上：\(error.localizedDescription)"
      }
      hasSaved = LiveStyle.saved != nil
      isTesting = false
    }
  }
}
