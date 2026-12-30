//
//  TranslateSettingsView.swift
//
//  翻译用哪一种、离线语言包，以及各家的 API Key 和模型。
//

import HamsterKit
import SwiftUI
#if compiler(>=6.3)
import Translation
#endif

/// 「翻译与语音」页里的翻译部分
struct TranslateSection: View {
  @State private var engine = AssistantSettings.translateEngine

  var body: some View {
    Section {
      Picker("服务", selection: $engine) { ForEach(TranslateEngine.allCases) { Text($0 == .local ? "苹果本地" : $0.title).tag($0) } }
        .pickerStyle(.menu)
        .onChange(of: engine) { AssistantSettings.translateEngine = $0 }
      if engine == .local {
        #if compiler(>=6.3)
        if #available(iOS 26.0, *) {
          LanguagePackRow(title: "中英语言包", other: .english)
          LanguagePackRow(title: "中日语言包", other: .japanese)
        }
        #endif
        if !LocalTranslator.isSupported { Text("需要 iOS 26").foregroundColor(.secondary) }
      } else {
        ProviderLink(engine: engine, title: "API Key 与模型").id(engine)
      }
      TestTranslateRow { try await Translator.translate("你好", to: .english) }.id(engine)
    } header: {
      Text("翻译")
    } footer: {
      if engine != .local {
        Text("输入的文字会发送给\(engine.title)。")
      } else if !AssistantSettings.apiKey.isEmpty {
        Text("本地译不了时，会改用硅基流动。")
      }
    }
  }
}

/// 进一家服务商的设置，没填 Key 的在右边提醒
struct ProviderLink: View {
  let engine: TranslateEngine
  let title: String
  @State private var hasKey = true

  var body: some View {
    ValueLink(title, value: hasKey ? "" : "未填 Key") { ProviderView(engine: engine) }
      .onAppear { hasKey = !AssistantSettings.apiKey(for: engine).isEmpty }
  }
}

#if compiler(>=6.3)
/// 一对语言的离线语言包，点下载会出来苹果自己的下载窗口
@available(iOS 26.0, *)
private struct LanguagePackRow: View {
  let title: String
  let other: TranslateTarget
  @State private var status: LanguageAvailability.Status?
  @State private var download: TranslationSession.Configuration?

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      switch status {
      case .installed: Image(systemName: "checkmark").foregroundColor(.secondary).accessibilityLabel("已下载")
      case .supported: Button("下载", action: start)
      case .unsupported: Text("这台设备用不了").foregroundColor(.secondary)
      default: ProgressView()
      }
    }
    .task { await check() }
    .translationTask(download) { session in
      try? await session.prepareTranslation()
      await check()
    }
  }

  private func start() {
    guard download == nil else { download?.invalidate(); return }
    let source = TranslateTarget.chinese.language, target = other.language
    if #available(iOS 26.4, *) {
      download = .init(source: source, target: target, preferredStrategy: .lowLatency)
    } else {
      download = .init(source: source, target: target)
    }
  }

  private func check() async {
    let availability: LanguageAvailability
    if #available(iOS 26.4, *) { availability = LanguageAvailability(preferredStrategy: .lowLatency) } else { availability = LanguageAvailability() }
    status = await availability.status(from: TranslateTarget.chinese.language, to: other.language)
  }
}
#endif

/// 译一句「你好」试试
private struct TestTranslateRow: View {
  let run: () async throws -> String
  @State private var isTesting = false
  @State private var result = ""
  @State private var problem = ""

  var body: some View {
    Button {
      isTesting = true
      result = ""
      problem = ""
      Task { @MainActor in
        do { result = try await run() } catch { problem = error.localizedDescription }
        isTesting = false
      }
    } label: {
      HStack {
        Text("测试")
        Spacer()
        if isTesting { ProgressView() } else if !result.isEmpty { Text("你好 → \(result)").foregroundColor(.secondary) }
      }
    }
    .disabled(isTesting)
    if !problem.isEmpty { Text(problem).font(.footnote).foregroundColor(.red) }
  }
}

/// 一家的 Key 和模型
struct ProviderView: View {
  let engine: TranslateEngine
  @State private var key = ""
  @State private var hasKey: Bool
  @State private var problem = ""
  @State private var model: String
  @State private var speechModel = AssistantSettings.speechModel
  @State private var baseURL = AssistantSettings.baseURL
  @State private var asksToDelete = false

  init(engine: TranslateEngine) {
    self.engine = engine
    _hasKey = State(initialValue: !AssistantSettings.apiKey(for: engine).isEmpty)
    _model = State(initialValue: AssistantSettings.translateModel(for: engine))
  }

  var body: some View {
    List {
      Section("API Key") {
        SecureField(hasKey ? "已保存，粘贴新的可以替换" : "粘贴 API Key", text: $key)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onSubmit(save)
        if !key.isEmpty { Button("保存", action: save) }
        if hasKey {
          TestTranslateRow { try await AssistantClient(engine: engine).translate("你好", to: .english) }.id(model)
        } else if let page = engine.keyPage {
          Link(destination: page) {
            HStack {
              Text("创建 API Key")
              Spacer()
              Image(systemName: "arrow.up.right").font(.footnote)
            }
          }
        }
      }

      Section {
        ValueLink("翻译模型", value: model) { ModelPickerView(isSpeech: false, engine: engine, model: $model) }
          .onChange(of: model) { AssistantSettings.setTranslateModel($0, for: engine) }
        if engine == .siliconflow {
          ValueLink("语音模型", value: speechModel) { ModelPickerView(isSpeech: true, model: $speechModel) }
            .onChange(of: speechModel) { AssistantSettings.speechModel = $0 }
        }
      } footer: {
        switch engine {
        case .local, .siliconflow: EmptyView()
        case .gemini: Text("按用量收费。测试不通过时，换成 gemini-3.1-flash-lite。")
        default: Text("按用量收费。")
        }
      }

      if engine == .siliconflow {
        Section("服务地址") {
          TextField("服务地址", text: $baseURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .onChange(of: baseURL) { AssistantSettings.baseURL = $0 }
        }
      }

      if hasKey {
        Section { Button("删除 Key", role: .destructive) { asksToDelete = true } }
      }
    }
    .navigationTitle(engine.title)
    .navigationBarTitleDisplayMode(.inline)
    .problemAlert("没保存成", $problem)
    .confirmationDialog("删除 Key？", isPresented: $asksToDelete, titleVisibility: .visible) {
      Button("删除", role: .destructive) {
        AssistantSettings.saveAPIKey("", for: engine)
        hasKey = false
      }
    } message: {
      Text("删除后要重新填写。")
    }
  }

  private func save() {
    guard !key.isEmpty else { return }
    let status = AssistantSettings.saveAPIKey(key, for: engine)
    hasKey = !AssistantSettings.apiKey(for: engine).isEmpty
    if status == errSecSuccess, hasKey { key = "" } else { problem = "系统错误 \(status)" }
  }
}

private extension TranslateEngine {
  /// 在哪里创建 Key
  var keyPage: URL? {
    switch self {
    case .local: return nil
    case .siliconflow: return URL(string: "https://cloud.siliconflow.cn/account/ak")
    case .openai: return URL(string: "https://platform.openai.com/api-keys")
    case .claude: return URL(string: "https://platform.claude.com/settings/keys")
    case .gemini: return URL(string: "https://aistudio.google.com/apikey")
    case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")
    }
  }
}
