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
    List {
      Section {
        Toggle(isOn: $frost) {
          VStack(alignment: .leading, spacing: 2) {
            Text("白霜词库")
            if !updater.frostVersion.isEmpty { Text(updater.frostVersion).font(.footnote).foregroundColor(.secondary) }
          }
        }
        .onChange(of: frost) { AssistantSettings.updatesFrost = $0 }
        Toggle("翻译和语音模型", isOn: $models)
          .onChange(of: models) { AssistantSettings.updatesModels = $0 }
      } footer: {
        Text("每月一次，连着 Wi‑Fi 时检查。打字记录和自己加的词库不动。")
      }
      if !updater.note.isEmpty {
        Section("上次检查") { Text(updater.note).font(.footnote).foregroundColor(.secondary) }
      }
    }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        if updater.isRunning {
          ProgressView()
        } else {
          Button { Task { await updater.run() } } label: { Image(systemName: "arrow.clockwise") }
            .disabled(!(frost || models)).accessibilityLabel("现在检查")
        }
      }
    }
  }
}
