//
//  ModelPickerView.swift
//
//  选翻译或语音模型：从服务商那里列出来，也可以手填。
//

import HamsterKit
import SwiftUI

struct ModelPickerView: View {
  let isSpeech: Bool
  var engine = TranslateEngine.siliconflow
  @Binding var model: String
  @Environment(\.dismiss) private var dismiss
  @State private var models: [String] = []
  @State private var text = ""
  @State private var search = ""
  @State private var message = "正在列出模型…"

  var body: some View {
    NavigationView {
      List {
        Section {
          TextField("模型名称", text: $text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Button("使用这个名称") { choose(text) }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || text == model)
          Button("恢复默认") { choose(isSpeech ? AssistantSettings.defaultSpeechModel : engine.defaultModel) }
        } header: {
          Text("手动填写")
        }
        Section {
          if !message.isEmpty { Text(message).foregroundColor(.secondary) }
          ForEach(models.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
            Button { choose(name) } label: {
              HStack {
                Text(name).foregroundColor(.primary)
                Spacer()
                if name == model { Image(systemName: "checkmark").foregroundColor(.accentColor) }
              }
            }
          }
        } header: {
          Text("服务商提供的")
        } footer: {
          Text("各个模型的收费不同，选之前可以在服务商网站上看价格。")
        }
      }
      .searchable(text: $search, prompt: "查找")
      .navigationTitle(isSpeech ? "语音模型" : "翻译模型")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
    }
    .navigationViewStyle(.stack)
    .task {
      text = model
      do {
        models = try await AssistantClient(engine: engine).models(speech: isSpeech)
        message = models.isEmpty ? "没有列出模型，请手动填写" : ""
      } catch {
        message = "没能列出：\(error.localizedDescription)"
      }
    }
  }

  private func choose(_ name: String) {
    model = name.trimmingCharacters(in: .whitespacesAndNewlines)
    dismiss()
  }
}
