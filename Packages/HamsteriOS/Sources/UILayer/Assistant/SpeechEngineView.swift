//
//  SpeechEngineView.swift
//
//  「语音」设置里的几行：选识别引擎，下载苹果语音模型。
//

import HamsterKit
import SwiftUI

struct SpeechEngineView: View {
  @State private var engine = SpeechSettings.engine
  @State private var language = SpeechSettings.language
  @State private var status: AppleSpeech.Status?
  @State private var isDownloading = false
  @State private var progress: Progress?
  @State private var problem = ""

  var body: some View {
    Picker("识别引擎", selection: $engine) {
      ForEach(SpeechEngine.allCases, id: \.self) { Text($0.title) }
    }
    .pickerStyle(.segmented)
    .onChange(of: engine) { SpeechSettings.engine = $0 }
    .task(id: language) { await refresh() }
    Text(engine.note).font(.footnote).foregroundColor(.secondary)
    if engine != .siliconflow {
      Picker("说的语言", selection: $language) {
        ForEach(SpeechLanguage.allCases, id: \.self) { Text($0.title) }
      }
      .pickerStyle(.segmented)
      .onChange(of: language) { SpeechSettings.language = $0 }
      .disabled(isDownloading)
      model
    }
  }

  @ViewBuilder private var model: some View {
    if isDownloading {
      if let progress = progress { ProgressView(progress) } else { Text("准备下载…").foregroundColor(.secondary) }
    } else {
      switch status {
      case nil: Text("正在检查语音模型…").foregroundColor(.secondary)
      case .installed: Label("语音模型已就绪", systemImage: "checkmark.circle.fill").foregroundColor(.green)
      case .downloading: Text("系统正在下载语音模型，请稍后再来看").foregroundColor(.secondary)
      case .missing: Button("下载语音模型", action: download)
      case .unsupported: Text("这台设备不支持，会改用硅基流动").foregroundColor(.secondary)
      }
      if !problem.isEmpty { Text(problem).foregroundColor(.red) }
    }
  }

  private func refresh() async {
    problem = ""
    status = await AppleSpeech.status(language)
    // 可能是系统听写下载的；登记一下，免得被系统清掉
    if status == .installed { try? await AppleSpeech.install(language) { _ in } }
  }

  private func download() {
    isDownloading = true
    problem = ""
    Task { @MainActor in
      do {
        try await AppleSpeech.install(language) { progress = $0 }
      } catch {
        problem = "没下载成：\(error.localizedDescription)"
      }
      status = await AppleSpeech.status(language)
      isDownloading = false
      progress = nil
    }
  }
}
