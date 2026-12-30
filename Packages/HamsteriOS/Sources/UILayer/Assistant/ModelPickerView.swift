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
  @State private var isLoading = true
  @State private var problem = ""

  private var original: String { isSpeech ? AssistantSettings.defaultSpeechModel : engine.defaultModel }

  /// 免费的，或者最便宜里最新的
  private var recommended: Set<String> { engine == .siliconflow ? AssistantSettings.knownFreeModels : AssistantSettings.knownRecommendedModels }

  var body: some View {
    List {
      Section {
        if isLoading { ProgressView().frame(maxWidth: .infinity) }
        if !problem.isEmpty { Text(problem).font(.footnote).foregroundColor(.red) }
        ForEach(models.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
          Button { choose(name) } label: {
            HStack {
              Text(name).foregroundColor(.primary)
              Spacer()
              if recommended.contains(name) { Text(engine == .siliconflow ? "免费" : "推荐").font(.footnote).foregroundColor(.secondary) }
              if name == model { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.accentColor) }
            }
          }
        }
      }

      Section("手动填写") {
        TextField("模型名称", text: $text)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onSubmit { choose(text) }
        if !text.trimmingCharacters(in: .whitespaces).isEmpty, text != model { Button("使用这个名称") { choose(text) } }
      }

      if model != original { Section { Button("恢复默认") { choose(original) } } }
    }
    .searchable(text: $search, prompt: "查找")
    .navigationTitle(isSpeech ? "语音模型" : "翻译模型")
    .navigationBarTitleDisplayMode(.inline)
    .task {
      text = model
      do { models = try await AssistantClient(engine: engine).models(speech: isSpeech) } catch { problem = error.localizedDescription }
      isLoading = false
    }
  }

  private func choose(_ name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    model = name
    dismiss()
  }
}
