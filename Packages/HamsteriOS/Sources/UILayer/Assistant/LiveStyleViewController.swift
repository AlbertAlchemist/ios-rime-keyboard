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

  var body: some View {
    Form {
      Section {
        Toggle("联网调试", isOn: $isEnabled)
          .onChange(of: isEnabled) { LiveStyle.isEnabled = $0 }
        TextField("电脑名.local 或 IP", text: $address)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .keyboardType(.URL)
          .onChange(of: address) { LiveStyle.address = $0 }
        Button(isTesting ? "连接中…" : "测试连接", action: test).disabled(isTesting || address.isEmpty)
        if !message.isEmpty { Text(message).foregroundColor(.secondary) }
      } footer: {
        Text("打开后，键盘弹出时每隔一两秒从这台电脑读一次样式，改了马上换上。手机和电脑要在同一个网络里。只下载样式，不会传出你打的字。平时请关掉。")
      }

      Section {
        Button("恢复自带样式", role: .destructive) {
          LiveStyle.saved = nil
          hasSaved = false
          message = ""
        }
        .disabled(!hasSaved)
      } footer: {
        Text(hasSaved ? "正在用下载来的样式，关掉联网调试也会继续用。" : "现在用的是自带样式。")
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
