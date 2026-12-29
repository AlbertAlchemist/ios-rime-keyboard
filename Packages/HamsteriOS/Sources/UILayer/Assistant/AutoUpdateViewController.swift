//
//  AutoUpdateViewController.swift
//
//  自动更新的设置页。
//

import HamsterKit
import SwiftUI
import UIKit

final class AutoUpdateViewController: UIHostingController<AutoUpdateView> {
  init() {
    super.init(rootView: AutoUpdateView())
    title = "自动更新"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct AutoUpdateView: View {
  @ObservedObject private var updater = AutoUpdate.shared
  @State private var frost = AssistantSettings.updatesFrost
  @State private var models = AssistantSettings.updatesModels

  var body: some View {
    Form {
      Section {
        Toggle("白霜词库", isOn: $frost)
          .onChange(of: frost) { AssistantSettings.updatesFrost = $0 }
        if !updater.frostVersion.isEmpty {
          HStack {
            Text("现在的版本")
            Spacer()
            Text(updater.frostVersion).foregroundColor(.secondary)
          }
        }
      } footer: {
        Text("只换官方的词库和方案文件。打字记录、自定义短语、自己加的词库和设置都不动。换完会试打一次，打不出字就自动退回旧版。")
      }
      Section {
        Toggle("翻译和语音模型", isOn: $models)
          .onChange(of: models) { AssistantSettings.updatesModels = $0 }
      } footer: {
        Text("硅基流动只在免费名单里换；其他几家换成最便宜里最新的。都是试用成功才换，自己另选的模型只要还能用就不动。")
      }
      Section {
        Button(updater.isRunning ? "检查中…" : "现在检查") { Task { await updater.run() } }
          .disabled(updater.isRunning || !(frost || models))
        if !updater.note.isEmpty { Text(updater.note).font(.footnote).foregroundColor(.secondary) }
      } footer: {
        Text("每月一次，连着 Wi-Fi 才检查：打开本 App 时，或者手机充电时由系统在后台进行。想更准时，可以在「快捷指令」里建一个自动化，运行「检查阳的更新」。")
      }
    }
  }
}
