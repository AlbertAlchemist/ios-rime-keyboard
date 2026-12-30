//
//  AssistantSettings.swift
//
//  翻译、语音与剪贴板的设置。App 里填，键盘里读。
//

import Foundation
import Security

public enum AssistantSettings {
  public static let defaultBaseURL = "https://api.siliconflow.cn/v1"
  public static let defaultTranslateModel = "tencent/Hunyuan-MT-7B"
  public static let defaultSpeechModel = "FunAudioLLM/SenseVoiceSmall"

  private static var store: UserDefaults { .hamster }

  private static func text(_ key: String, default value: String) -> String {
    let saved = store.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return saved.isEmpty ? value : saved
  }

  private static func flag(_ key: String, default value: Bool) -> Bool {
    store.object(forKey: key) == nil ? value : store.bool(forKey: key)
  }

  /// 服务地址，兼容 OpenAI 格式
  public static var baseURL: String {
    get { text("assistant.baseURL", default: defaultBaseURL) }
    set { store.set(newValue, forKey: "assistant.baseURL") }
  }

  public static var translateModel: String {
    get { text("assistant.translateModel", default: defaultTranslateModel) }
    set { store.set(newValue, forKey: "assistant.translateModel") }
  }

  /// 翻译用哪一种，默认本地
  public static var translateEngine: TranslateEngine {
    get { TranslateEngine(rawValue: text("assistant.translateEngine", default: "")) ?? .local }
    set { store.set(newValue.rawValue, forKey: "assistant.translateEngine") }
  }

  /// 各家用的翻译模型。硅基流动的就是 translateModel
  private static func modelKey(_ engine: TranslateEngine) -> String {
    engine == .siliconflow ? "assistant.translateModel" : "assistant.translateModel.\(engine.rawValue)"
  }

  public static func translateModel(for engine: TranslateEngine) -> String {
    text(modelKey(engine), default: engine.defaultModel)
  }

  public static func setTranslateModel(_ model: String, for engine: TranslateEngine) {
    store.set(model, forKey: modelKey(engine))
  }

  public static var speechModel: String {
    get { text("assistant.speechModel", default: defaultSpeechModel) }
    set { store.set(newValue, forKey: "assistant.speechModel") }
  }

  /// 翻译目标语言，见 TranslateTarget
  public static var translateTarget: String {
    get { text("assistant.translateTarget", default: "auto") }
    set { store.set(newValue, forKey: "assistant.translateTarget") }
  }

  /// 按住空格说话；关掉后按住空格仍是移动光标
  public static var holdSpaceToTalk: Bool {
    get { flag("assistant.holdSpaceToTalk", default: true) }
    set { store.set(newValue, forKey: "assistant.holdSpaceToTalk") }
  }

  /// 直接显示在工具栏上的按钮，按顺序
  public static var toolbarItems: [KeyboardTool] {
    get { KeyboardTool.parse(store.stringArray(forKey: "assistant.toolbarItems")) }
    set { store.set(newValue.map(\.rawValue), forKey: "assistant.toolbarItems") }
  }

  /// 打字停顿时让 Apple 智能按上文校准首选
  public static var usesAppleJudge: Bool {
    get { flag("assistant.usesAppleJudge", default: false) }
    set { store.set(newValue, forKey: "assistant.usesAppleJudge") }
  }

  /// 键盘最近一次调用 Apple 智能的结果，给人看。只有时间和用时，不含打的字
  public static var appleJudgeNote: String {
    get { text("assistant.appleJudgeNote", default: "") }
    set { store.set(newValue, forKey: "assistant.appleJudgeNote") }
  }

  /// 按键纠错：有把握时直接改，按空格上屏的就是改好的。关掉时只排在第二个
  public static var autoCorrects: Bool {
    get { flag("assistant.autoCorrects", default: true) }
    set { store.set(newValue, forKey: "assistant.autoCorrects") }
  }

  /// 按键纠错：打错成旁边的键时，补上改好的候选。中英文都管
  public static var suggestsNeighborKeys: Bool {
    get { flag("assistant.suggestsNeighborKeys", default: true) }
    set { store.set(newValue, forKey: "assistant.suggestsNeighborKeys") }
  }

  /// 直接在按键上手写，自动和打字区分
  public static var writesOnKeys: Bool {
    get { flag("assistant.writesOnKeys", default: true) }
    set { store.set(newValue, forKey: "assistant.writesOnKeys") }
  }

  /// 按键震动用苹果键盘的那一种；关掉后按「震动强度」
  public static var usesAppleHaptics: Bool {
    get { flag("assistant.usesAppleHaptics", default: true) }
    set { store.set(newValue, forKey: "assistant.usesAppleHaptics") }
  }

  // MARK: - 每月自动更新

  public static var updatesFrost: Bool {
    get { flag("update.frost", default: true) }
    set { store.set(newValue, forKey: "update.frost") }
  }

  public static var updatesModels: Bool {
    get { flag("update.models", default: true) }
    set { store.set(newValue, forKey: "update.models") }
  }

  /// 上次检查成功的时间
  public static var lastUpdateCheck: Date {
    get { Date(timeIntervalSince1970: store.double(forKey: "update.last")) }
    set { store.set(newValue.timeIntervalSince1970, forKey: "update.last") }
  }

  /// 上次检查的结果，给人看
  public static var updateNote: String {
    get { text("update.note", default: "") }
    set { store.set(newValue, forKey: "update.note") }
  }

  /// 出现在免费名单里过的模型
  public static var knownFreeModels: Set<String> {
    get { Set((store.stringArray(forKey: "update.knownModels") ?? []) + [defaultTranslateModel, defaultSpeechModel]) }
    set { store.set(newValue.sorted(), forKey: "update.knownModels") }
  }

  /// 推荐过的收费模型
  public static var knownRecommendedModels: Set<String> {
    get { Set((store.stringArray(forKey: "update.knownRecommended") ?? []) + TranslateEngine.paid.map(\.defaultModel)) }
    set { store.set(newValue.sorted(), forKey: "update.knownRecommended") }
  }

  /// 边说边出字：说话时反复识别已经录到的部分
  public static var streamsSpeech: Bool {
    get { flag("assistant.streamsSpeech", default: true) }
    set { store.set(newValue, forKey: "assistant.streamsSpeech") }
  }

  /// 上次语音的用时，给挑模型作参考
  public static var speechTiming: String {
    get { text("assistant.speechTiming", default: "") }
    set { store.set(newValue, forKey: "assistant.speechTiming") }
  }

  // MARK: - MCP

  public static var mcpEnabled: Bool {
    get { flag("mcp.enabled", default: false) }
    set { store.set(newValue, forKey: "mcp.enabled") }
  }

  /// 允许 MCP 碰打字习惯和剪贴板历史
  public static var mcpAllowsPersonalData: Bool {
    get { flag("mcp.personalData", default: false) }
    set { store.set(newValue, forKey: "mcp.personalData") }
  }

  /// MCP 的令牌，第一次用时随机生成
  public static var mcpToken: String {
    let saved = secret("mcpToken")
    return saved.isEmpty ? renewMCPToken() : saved
  }

  @discardableResult
  public static func renewMCPToken() -> String {
    var bytes = [UInt8](repeating: 0, count: 24)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return "" }
    let token = bytes.map { String(format: "%02x", $0) }.joined()
    return saveSecret(token, for: "mcpToken") == errSecSuccess ? token : ""
  }

  /// 记录剪贴板历史（只存在本机）
  public static var recordClipboard: Bool {
    get { flag("assistant.recordClipboard", default: true) }
    set { store.set(newValue, forKey: "assistant.recordClipboard") }
  }

  /// 上次看到的剪贴板编号。比较编号不会触发系统的粘贴提示
  public static var pasteboardChangeCount: Int {
    get { store.integer(forKey: "assistant.pasteboardChangeCount") }
    set { store.set(newValue, forKey: "assistant.pasteboardChangeCount") }
  }

  // MARK: - API Key

  /// Key 放在钥匙串里，以 AppGroup 作访问组，App 与键盘共用
  private static func keyQuery(_ account: String) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "mykeys.assistant",
      kSecAttrAccount as String: account,
    ]
    if HamsterConstants.appGroupAvailable {
      query[kSecAttrAccessGroup as String] = HamsterConstants.appGroupName
    }
    return query
  }

  /// 硅基流动的 Key，语音识别也用它
  public static var apiKey: String { apiKey(for: .siliconflow) }

  public static func apiKey(for engine: TranslateEngine) -> String { secret(keyAccount(engine)) }

  /// 每家各存一份；硅基流动沿用以前的名字
  static func keyAccount(_ engine: TranslateEngine) -> String {
    engine == .siliconflow ? "apiKey" : "apiKey.\(engine.rawValue)"
  }

  private static func secret(_ account: String) -> String {
    var query = keyQuery(account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }

  /// 保存 Key，传空字符串则删除。返回系统错误码，0 表示成功
  @discardableResult
  public static func saveAPIKey(_ key: String, for engine: TranslateEngine = .siliconflow) -> OSStatus { saveSecret(key, for: keyAccount(engine)) }

  private static func saveSecret(_ key: String, for account: String) -> OSStatus {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let deleted = SecItemDelete(keyQuery(account) as CFDictionary)
    guard !key.isEmpty else { return deleted == errSecItemNotFound ? errSecSuccess : deleted }
    var item = keyQuery(account)
    item[kSecValueData as String] = Data(key.utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil)
  }
}
