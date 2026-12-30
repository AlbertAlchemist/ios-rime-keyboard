//
//  MCPService.swift
//
//  手机上的 MCP 服务：让电脑上的 AI 直接管理这个输入法。
//

import Combine
import HamsterFileServer
import HamsterKeyboardKit
import HamsterKit
import RimeKit
import UIKit

public final class MCPService: ObservableObject {
  public static let shared = MCPService()
  static let port: UInt = 47866

  @Published private(set) var problem: String?
  /// 最近的调用，新的在前
  @Published private(set) var calls: [String] = []

  private lazy var endpoint: MCPEndpoint = {
    let endpoint = MCPEndpoint(tools: Self.tools())
    endpoint.onCall = { name in
      DispatchQueue.main.async { [weak self] in
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        self?.calls = Array((["\(time)  \(name)"] + (self?.calls ?? [])).prefix(20))
      }
    }
    return endpoint
  }()

  private lazy var server = MCPServer(port: Self.port, token: { AssistantSettings.mcpToken }) { [weak self] in await self?.endpoint.handle($0) }

  /// 按开关启动或停止
  public func refresh() {
    guard AssistantSettings.mcpEnabled else {
      server.stop()
      problem = nil
      return
    }
    do {
      try server.start()
      problem = nil
    } catch {
      problem = error.localizedDescription
    }
  }

  // MARK: - 工具

  static func json(_ value: Any) -> String {
    let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
  }

  private struct Setting {
    var name: String
    var get: () -> Any
    /// 先检查，返回真正去改的动作
    var change: (Any) throws -> () -> Void

    static func flag(_ name: String, _ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) -> Setting {
      Setting(name: name, get: get) { value in
        guard let value = value as? Bool else { throw MCPError("\(name) 要写 true 或 false") }
        return { set(value) }
      }
    }

    static func text(_ name: String, options: [String]? = nil, _ get: @escaping () -> String, _ set: @escaping (String) -> Void) -> Setting {
      Setting(name: name, get: get) { value in
        guard let value = value as? String else { throw MCPError("\(name) 要写文字") }
        if let options = options, !options.contains(value) { throw MCPError("\(name) 可以是 \(options.joined(separator: "、"))") }
        return { set(value) }
      }
    }
  }

  /// 能改的开关和选项。服务地址和 API Key 只能在手机上改，免得 Key 被送到别处；MCP 自己的权限也一样
  private static let settings: [Setting] = [
    .text("translateEngine", options: TranslateEngine.allCases.map(\.rawValue), { AssistantSettings.translateEngine.rawValue }, { AssistantSettings.translateEngine = TranslateEngine(rawValue: $0) ?? .local }),
    .text("translateModel", { AssistantSettings.translateModel }, { AssistantSettings.translateModel = $0 }),
    .text("speechModel", { AssistantSettings.speechModel }, { AssistantSettings.speechModel = $0 }),
    .text("appearanceMode", options: AppearanceMode.allCases.map(\.rawValue), { AppearanceMode.current.rawValue }, { AppearanceMode.current = AppearanceMode(rawValue: $0) ?? .automatic }),
    .text("translateTarget", options: TranslateTarget.allCases.map(\.rawValue), { AssistantSettings.translateTarget }, { AssistantSettings.translateTarget = $0 }),
    .text("speechEngine", options: SpeechEngine.allCases.map(\.rawValue), { SpeechSettings.engine.rawValue }, { SpeechSettings.engine = SpeechEngine(rawValue: $0) ?? .both }),
    .text("speechLanguage", options: SpeechLanguage.allCases.map(\.rawValue), { SpeechSettings.language.rawValue }, { SpeechSettings.language = SpeechLanguage(rawValue: $0) ?? .chinese }),
    .flag("streamsSpeech", { AssistantSettings.streamsSpeech }, { AssistantSettings.streamsSpeech = $0 }),
    .flag("holdSpaceToTalk", { AssistantSettings.holdSpaceToTalk }, { AssistantSettings.holdSpaceToTalk = $0 }),
    .flag("suggestsNeighborKeys", { AssistantSettings.suggestsNeighborKeys }, { AssistantSettings.suggestsNeighborKeys = $0 }),
    .flag("autoCorrects", { AssistantSettings.autoCorrects }, { AssistantSettings.autoCorrects = $0 }),
    .flag("writesOnKeys", { AssistantSettings.writesOnKeys }, { AssistantSettings.writesOnKeys = $0 }),
    .flag("usesAppleHaptics", { AssistantSettings.usesAppleHaptics }, { AssistantSettings.usesAppleHaptics = $0 }),
    .flag("usesAppleJudge", { AssistantSettings.usesAppleJudge }, { AssistantSettings.usesAppleJudge = $0 }),
    .flag("updatesFrost", { AssistantSettings.updatesFrost }, { AssistantSettings.updatesFrost = $0 }),
    .flag("updatesModels", { AssistantSettings.updatesModels }, { AssistantSettings.updatesModels = $0 }),
    .flag("recordClipboard", { AssistantSettings.recordClipboard }, { AssistantSettings.recordClipboard = $0 }),
    Setting(name: "toolbarItems", get: { AssistantSettings.toolbarItems.map(\.rawValue) }) { value in
      let names = value as? [String] ?? [], items = names.compactMap(KeyboardTool.init(rawValue:))
      guard !names.isEmpty, items.count == names.count, Set(names).count == names.count else { throw MCPError("toolbarItems 可以是 \(KeyboardTool.allCases.map(\.rawValue))，不能重复") }
      return { AssistantSettings.toolbarItems = items }
    },
  ] + TranslateEngine.paid.map { engine in
    .text("translateModel.\(engine.rawValue)", { AssistantSettings.translateModel(for: engine) }, { AssistantSettings.setTranslateModel($0, for: engine) })
  }

  private static func currentSettings() -> [String: Any] {
    Dictionary(uniqueKeysWithValues: settings.map { ($0.name, $0.get()) })
  }

  static func change(_ values: [String: Any]) throws {
    // 先全部检查，再一起改
    try values.map { name, value -> () -> Void in
      guard let setting = settings.first(where: { $0.name == name }) else { throw MCPError("没有 \(name) 这一项") }
      return try setting.change(value)
    }.forEach { $0() }
    AppearanceSignal.post()
  }

  private static func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("mcp-\(UUID().uuidString).yaml")
  }

  @MainActor private static func deploy() throws {
    let container = HamsterAppDependencyContainer.shared
    var configuration = container.configuration
    try container.rimeContext.deployment(configuration: &configuration)
    container.configuration = configuration
  }

  /// 在 App 里试打一串编码。只看候选，不上屏，不影响打字习惯
  @MainActor private static func tryInput(_ keys: String, schema: String?, count: Int) throws -> String {
    guard keys.utf8.count <= 100, keys.unicodeScalars.allSatisfy({ (0x20 ... 0x7E).contains($0.value) }) else { throw MCPError("编码只能是 100 个以内的英文字母和符号") }
    let rime = Rime.shared, context = HamsterAppDependencyContainer.shared.rimeContext
    guard !rime.isRunning() else { throw MCPError("正在部署，请稍后再试") }
    rime.start(Rime.createTraits(sharedSupportDir: FileManager.sandboxSharedSupportDirectory.path, userDataDir: FileManager.sandboxUserDataDirectory.path))
    defer { rime.shutdown() }
    guard let id = schema ?? context.currentSchema?.schemaId, rime.setSchema(id) else { throw MCPError("没有这个方案") }
    for key in keys { _ = rime.inputKey(String(key)) }
    let words = rime.candidateListWithIndex(index: 0, andCount: count).map { $0.comment.isEmpty ? $0.text : "\($0.text)  \($0.comment)" }
    let preedit = rime.context().composition?.preedit ?? ""
    rime.cleanComposition()
    return "编码：\(preedit)\n" + words.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
  }

  private static func tools() -> [MCPTool] {
    let files = MCPFiles(
      roots: [
        "rime": FileManager.sandboxUserDataDirectory,
        "shared": FileManager.sandboxSharedSupportDirectory,
        "keyboard": FileManager.appGroupUserDataDirectoryURL,
        "logs": FileManager.sandboxRimeLogDirectory,
        "skins": SkinStore.root,
        "fonts": KeyboardFonts.folder,
      ],
      backup: FileManager.sandboxDirectory.appendingPathComponent("mcp-backup"),
      allowsPersonalData: { AssistantSettings.mcpAllowsPersonalData },
      onChange: { path in if path.hasPrefix("skins") || path.hasPrefix("fonts") { AppearanceSignal.post() } }
    )
    let personal = {
      guard AssistantSettings.mcpAllowsPersonalData else { throw MCPError("要先在手机 App 的「MCP」页打开「打字记录和剪贴板」") }
    }
    return [
      MCPTool("get_status", "看输入法的版本、当前方案、权限和各项设置", isReadOnly: true) { _ in
        await MainActor.run {
          let context = HamsterAppDependencyContainer.shared.rimeContext
          let info = Bundle.main.infoDictionary ?? [:]
          return json([
            "version": info["CFBundleShortVersionString"] ?? "",
            "system": UIDevice.current.systemVersion,
            "schema": context.currentSchema?.schemaId ?? "",
            "filledAPIKeys": TranslateEngine.online.filter { !AssistantSettings.apiKey(for: $0).isEmpty }.map(\.rawValue),
            "lastSpeech": AssistantSettings.speechTiming,
            "allowsPersonalData": AssistantSettings.mcpAllowsPersonalData,
            "sharedFolderAvailable": HamsterConstants.appGroupAvailable,
            "settings": currentSettings(),
            "skin": SkinStore.current ?? "",
            "font": KeyboardFonts.active,
          ])
        }
      },
      MCPTool("set_settings", "改开关和选项，只写要改的。可用的项目见 get_status 的 settings。API Key 和服务地址只能在手机上改", ["values*": "要改的项目，如 {\"speechModel\": \"…\", \"streamsSpeech\": true}"]) { arguments in
        guard let values = arguments["values"] as? [String: Any], !values.isEmpty else { throw MCPError("缺少参数 values") }
        try change(values)
        return json(currentSettings())
      },
      MCPTool("list_models", "列出服务商提供的模型", ["kind": "speech 或 translate"], isReadOnly: true) { arguments in
        try await AssistantClient().models(speech: arguments.text("kind") == "speech").joined(separator: "\n")
      },
      MCPTool("translate", "按当前的翻译设置译一段话，试效果用。用在线服务时会用掉 API 额度", ["text": "原文", "target?": "auto、chinese、english 或 japanese"], isReadOnly: true) { arguments in
        try await Translator.translate(arguments.text("text"), to: TranslateTarget(rawValue: arguments["target"] as? String ?? "auto") ?? .auto)
      },
      MCPTool("list_schemas", "列出输入方案，标出启用的和正在用的", isReadOnly: true) { _ in
        await MainActor.run {
          let context = HamsterAppDependencyContainer.shared.rimeContext
          return context.schemas.map { schema in
            let marks = [context.selectSchemas.contains(schema) ? "已启用" : nil, context.currentSchema == schema ? "正在用" : nil].compactMap { $0 }
            return "\(schema.schemaId)\t\(schema.schemaName)\t\(marks.joined(separator: "、"))"
          }.joined(separator: "\n")
        }
      },
      MCPTool("select_schema", "换成另一个输入方案，没启用的会先启用", ["id": "方案编号，见 list_schemas"]) { arguments in
        let id = try arguments.text("id")
        return try await MainActor.run {
          let context = HamsterAppDependencyContainer.shared.rimeContext
          guard let schema = context.schemas.first(where: { $0.schemaId == id }) else { throw MCPError("没有这个方案") }
          if !context.selectSchemas.contains(schema) { context.appendSelectSchema(schema) }
          context.setCurrentSchema(schema)
          return "已换成 \(schema.schemaName)"
        }
      },
      MCPTool("deploy", "重新部署。改了词库、方案或 hamster.custom.yaml 之后要做，大词库可能要一两分钟") { _ in
        try await deploy()
        return "部署完成"
      },
      MCPTool("try_input", "试打一串编码，看有哪些候选。不上屏，也不影响打字习惯", ["keys": "编码，如 nihao", "schema?": "方案编号，默认用正在用的", "count?#": "看几个候选，默认 10"], isReadOnly: true) { arguments in
        try await tryInput(arguments.text("keys"), schema: arguments["schema"] as? String, count: min(max(1, arguments["count"] as? Int ?? 10), 100))
      },
      MCPTool("get_keyboard_config", "读完整的键盘配置（YAML）：布局、按键、划动、工具栏、配色等", isReadOnly: true) { _ in
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try HamsterConfigurationRepositories.shared.saveToYAML(config: HamsterAppDependencyContainer.shared.configuration, path: file)
        return try String(contentsOf: file, encoding: .utf8)
      },
      MCPTool("set_keyboard_config", "改键盘配置（YAML），只写要改的部分，马上生效。列表（如 keyboards、colorSchemas）是整个替换，要写完整。返回改之前的整份配置，留着可以改回去", ["yaml": "配置，格式同 get_keyboard_config"]) { arguments in
        let file = temporaryFile(), old = temporaryFile()
        defer { [file, old].forEach { try? FileManager.default.removeItem(at: $0) } }
        try arguments.text("yaml").write(to: file, atomically: true, encoding: .utf8)
        let patch = try HamsterConfigurationRepositories.shared.loadFromYAML(file)
        let container = HamsterAppDependencyContainer.shared
        try HamsterConfigurationRepositories.shared.saveToYAML(config: container.configuration, path: old)
        let merged = try container.configuration.merge(with: patch, uniquingKeysWith: { _, new in new })
        let own = try container.applicationConfiguration.merge(with: patch, uniquingKeysWith: { _, new in new })
        await MainActor.run {
          container.configuration = merged
          container.applicationConfiguration = own
        }
        AppearanceSignal.post()
        return try "已保存。改之前是：\n" + String(contentsOf: old, encoding: .utf8)
      },
      MCPTool("get_style", "读叠加的外观样式（YAML），空表示用自带的", isReadOnly: true) { _ in LiveStyle.saved ?? "" },
      MCPTool("set_style", "换外观样式（YAML），马上生效，盖在皮肤上面。格式同项目里的 scripts/style.yaml：style、toolbar、keyboard、swipe、keyboards。写空的恢复自带", ["yaml": "整份样式"]) { arguments in
        let text = try arguments.text("yaml")
        if text.isEmpty { LiveStyle.saved = nil } else { try LiveStyle.save(text) }
        AppearanceSignal.post()
        return text.isEmpty ? "已恢复自带样式" : "已保存"
      },
      MCPTool("get_clipboard_history", "读键盘记下的剪贴板历史", isReadOnly: true) { _ in
        try personal()
        return json(ClipboardHistory().items)
      },
      MCPTool("add_clipboard_item", "往剪贴板历史里加一条，在键盘的剪贴板面板里能点出来", ["text": "内容"]) { arguments in
        try personal()
        var history = ClipboardHistory()
        try history.add(arguments.text("text"))
        return "已加上"
      },
    ] + appearanceTools() + files.tools
  }
}
