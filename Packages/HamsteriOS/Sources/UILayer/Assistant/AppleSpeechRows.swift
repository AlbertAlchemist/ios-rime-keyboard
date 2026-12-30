//
//  AppleSpeechRows.swift
//
//  苹果识别说哪种语言，要的语音模型没下载就给个下载按钮。
//

import HamsterKit
import SwiftUI

struct AppleSpeechRows: View {
  @State private var language = SpeechSettings.language
  @State private var status: AppleSpeech.Status?
  @State private var isDownloading = false
  @State private var progress: Progress?
  @State private var problem = ""

  var body: some View {
    Picker("语言", selection: $language) { ForEach(SpeechLanguage.allCases, id: \.self) { Text($0.title) } }
      .pickerStyle(.menu)
      .disabled(isDownloading)
      .onChange(of: language) { SpeechSettings.language = $0 }
      .task(id: language) { await refresh() }
      .problemAlert("没下载成", $problem)
    // 准备好了就不用提
    if isDownloading || status != nil && status != .installed { model }
  }

  private var model: some View {
    HStack {
      Text("语音模型")
      Spacer()
      if isDownloading {
        if let progress = progress { ProgressView(progress).labelsHidden().frame(width: 80) } else { ProgressView() }
      } else {
        switch status {
        case .missing: Button("下载", action: download)
        case .downloading: Text("系统正在下载").foregroundColor(.secondary)
        case .unsupported: Text("这台设备用不了").foregroundColor(.secondary)
        default: EmptyView()
        }
      }
    }
  }

  private func refresh() async {
    status = await AppleSpeech.status(language)
    // 可能是系统听写下载的；登记一下，免得被系统清掉
    if status == .installed { try? await AppleSpeech.install(language) { _ in } }
  }

  private func download() {
    isDownloading = true
    Task { @MainActor in
      do {
        try await AppleSpeech.install(language) { progress = $0 }
      } catch {
        problem = error.localizedDescription
      }
      status = await AppleSpeech.status(language)
      isDownloading = false
      progress = nil
    }
  }
}
