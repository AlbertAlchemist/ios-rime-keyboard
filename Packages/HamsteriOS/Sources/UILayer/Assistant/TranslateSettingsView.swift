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
      Picker("翻译用", selection: $engine) {
        ForEach(TranslateEngine.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.menu)
      .onChange(of: engine) { AssistantSettings.translateEngine = $0 }
      if engine == .local {
        #if compiler(>=6.3)
        if #available(iOS 26.0, *) {
          LanguagePackRow(title: "中文和英文", other: .english)
          LanguagePackRow(title: "中文和日文", other: .japanese)
        }
        #endif
        if !LocalTranslator.isSupported { Text("本地翻译要 iOS 26 以上").foregroundColor(.secondary) }
      }
      TestTranslateRow { try await Translator.translate("你好", to: .english) }.id(engine)
      NavigationLink("API Key") { ProviderListView() }
    } header: {
      Text("翻译")
    } footer: {
      if engine == .local {
        Text("在手机上译，不联网、不要钱。支持 Apple 智能的手机，不下载语言包也可能能用。\n本地译不了时，填过硅基流动 Key 的会接着用硅基流动。")
      } else {
        Text("打的字会发给\(engine.title)。要先在「API Key」里填好它的 Key。")
      }
    }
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
      case .installed: Text("已下载").foregroundColor(.secondary)
      case .supported: Button("下载", action: start)
      case .unsupported: Text("这台设备不支持").foregroundColor(.secondary)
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
  @State private var message = ""

  var body: some View {
    Button(isTesting ? "测试中…" : "测试翻译") {
      isTesting = true
      message = ""
      Task { @MainActor in
        do { message = "正常：你好 → " + (try await run()) } catch { message = "失败：\(error.localizedDescription)" }
        isTesting = false
      }
    }
    .disabled(isTesting)
    if !message.isEmpty { Text(message).foregroundColor(.secondary) }
  }
}

/// 各家的 Key 填了没有
struct ProviderListView: View {
  @State private var filled: Set<TranslateEngine> = []

  var body: some View {
    Form {
      Section {
        ForEach(TranslateEngine.online) { engine in
          NavigationLink { ProviderView(engine: engine) } label: {
            HStack {
              Text(engine.title)
              Spacer()
              Text(filled.contains(engine) ? "已填" : "未填").foregroundColor(.secondary)
            }
          }
        }
      } footer: {
        Text("Key 只存在这台手机的钥匙串里，不会进备份。硅基流动的翻译和语音模型是免费的，其他几家按用量收费。")
      }
    }
    .navigationTitle("API Key")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { filled = Set(TranslateEngine.online.filter { !AssistantSettings.apiKey(for: $0).isEmpty }) }
  }
}

/// 一家的 Key 和模型
private struct ProviderView: View {
  let engine: TranslateEngine
  @State private var key = ""
  @State private var hasKey: Bool
  @State private var message = ""
  @State private var model: String
  @State private var picksModel = false
  @State private var baseURL = AssistantSettings.baseURL

  init(engine: TranslateEngine) {
    self.engine = engine
    _hasKey = State(initialValue: !AssistantSettings.apiKey(for: engine).isEmpty)
    _model = State(initialValue: AssistantSettings.translateModel(for: engine))
  }

  var body: some View {
    Form {
      Section {
        SecureField(hasKey ? "已保存，要换就在这里填新的" : "粘贴 API Key", text: $key)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button("保存", action: save).disabled(key.isEmpty)
        if hasKey {
          TestTranslateRow { try await AssistantClient(engine: engine).translate("你好", to: .english) }
          Button("删除 Key", role: .destructive) {
            AssistantSettings.saveAPIKey("", for: engine)
            hasKey = false
            message = "已删除"
          }
        }
        if !message.isEmpty { Text(message).foregroundColor(.secondary) }
      } header: {
        Text("API Key")
      } footer: {
        Text("在 \(engine.keyPage)创建。")
      }

      Section {
        Button { picksModel = true } label: {
          HStack {
            Text(model).foregroundColor(.primary)
            Spacer()
            if isRecommended { Text("推荐").foregroundColor(.secondary) }
          }
        }
        .sheet(isPresented: $picksModel) { ModelPickerView(isSpeech: false, engine: engine, model: $model) }
        .onChange(of: model) { AssistantSettings.setTranslateModel($0, for: engine) }
      } header: {
        Text("翻译模型")
      } footer: {
        Text(modelNote)
      }

      if engine == .siliconflow {
        Section {
          TextField("服务地址", text: $baseURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onChange(of: baseURL) { AssistantSettings.baseURL = $0 }
        } header: {
          Text("服务地址")
        } footer: {
          Text("可以换成别的兼容 OpenAI 格式的服务，翻译和语音都会用它。清空就恢复默认。")
        }
      }
    }
    .navigationTitle(engine.title)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var isRecommended: Bool {
    (engine == .siliconflow ? AssistantSettings.knownFreeModels : AssistantSettings.knownRecommendedModels).contains(model)
  }

  private var modelNote: String {
    switch engine {
    case .siliconflow: return "推荐的是免费模型。"
    case .gemini: return "推荐的是最便宜里最新的。Google 只让以前用过 Gemini 2.5 的账号用 gemini-2.5-flash-lite，测试不通过就换成 gemini-3.1-flash-lite，价格是它的三倍多。"
    default: return "推荐的是最便宜里最新的。"
    }
  }

  private func save() {
    let status = AssistantSettings.saveAPIKey(key, for: engine)
    hasKey = !AssistantSettings.apiKey(for: engine).isEmpty
    message = status == errSecSuccess && hasKey ? "已保存" : "没保存成（系统错误 \(status)）"
    if hasKey { key = "" }
  }
}

private extension TranslateEngine {
  /// 在哪里创建 Key
  var keyPage: String {
    switch self {
    case .local, .siliconflow: return "cloud.siliconflow.cn 的「API 密钥」里"
    case .openai: return "platform.openai.com/api-keys "
    case .claude: return "platform.claude.com/settings/keys "
    case .gemini: return "aistudio.google.com/apikey "
    case .deepseek: return "platform.deepseek.com/api_keys "
    }
  }
}
