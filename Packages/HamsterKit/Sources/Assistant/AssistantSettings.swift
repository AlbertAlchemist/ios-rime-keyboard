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
  private static var keyQuery: [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "mykeys.assistant",
      kSecAttrAccount as String: "apiKey",
    ]
    if HamsterConstants.appGroupAvailable {
      query[kSecAttrAccessGroup as String] = HamsterConstants.appGroupName
    }
    return query
  }

  public static var apiKey: String {
    var query = keyQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }

  /// 保存 Key，传空字符串则删除。返回系统错误码，0 表示成功
  @discardableResult
  public static func saveAPIKey(_ key: String) -> OSStatus {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let deleted = SecItemDelete(keyQuery as CFDictionary)
    guard !key.isEmpty else { return deleted == errSecItemNotFound ? errSecSuccess : deleted }
    var item = keyQuery
    item[kSecValueData as String] = Data(key.utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil)
  }
}
