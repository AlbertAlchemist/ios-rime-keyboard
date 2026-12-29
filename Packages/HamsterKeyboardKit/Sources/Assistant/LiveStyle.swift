//
//  LiveStyle.swift
//
//  联网调试：键盘显示着的时候，从自己的电脑读一份样式文件，变了就马上换上，不用重装 App。
//  只下载，不上传。文件里只有外观、布局和翻译措辞起作用，接口地址和 Key 不能从这里改。
//

import HamsterKit
import UIKit
import Yams

/// 配置文件里没有的外观细节
public struct KeyboardStyle: Codable, Equatable {
  public var plateLight: String?
  public var plateDark: String?
  public var plateRadius: Double?
  public var toolbarIconSize: Double?
  public var candidateRadius: Double?
  public var translateHeight: Double?
  public var translateDelay: Double?
  /// 翻译的措辞，{target} 换成语言，{text} 换成原文
  public var translatePrompt: String?

  public init() {}
  public static var current = KeyboardStyle()

  var radius: CGFloat { CGFloat(plateRadius ?? 10) }

  static func color(_ hex: String?) -> UIColor? {
    guard let hex = hex, hex.count == 7 || hex.count == 9, hex.hasPrefix("#"), var value = Int(hex.dropFirst(), radix: 16) else { return nil }
    if hex.count == 7 { value = value << 8 | 255 }
    return UIColor(red: CGFloat(value >> 24 & 255) / 255, green: CGFloat(value >> 16 & 255) / 255, blue: CGFloat(value >> 8 & 255) / 255, alpha: CGFloat(value & 255) / 255)
  }

  /// 没写的用 other 的
  func filled(with other: KeyboardStyle?) -> KeyboardStyle {
    func values(_ style: KeyboardStyle?) -> [String: Any] {
      (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(style))) as? [String: Any] ?? [:]
    }
    let all = values(other).merging(values(self)) { _, own in own }
    return (try? JSONDecoder().decode(KeyboardStyle.self, from: JSONSerialization.data(withJSONObject: all))) ?? self
  }
}

public enum LiveStyle {
  private static var store: UserDefaults { .hamster }

  public static var isEnabled: Bool {
    get { store.bool(forKey: "liveStyle.enabled") }
    set { store.set(newValue, forKey: "liveStyle.enabled") }
  }

  public static var address: String {
    get { store.string(forKey: "liveStyle.address") ?? "" }
    set { store.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "liveStyle.address") }
  }

  /// 最近一次下载的样式。关掉联网调试后继续用，直到恢复自带样式
  public static var saved: String? {
    get { store.string(forKey: "liveStyle.text") }
    set { store.set(newValue, forKey: "liveStyle.text") }
  }

  /// 只写电脑名或 IP 就补上端口和文件名
  static func url(for address: String) -> URL? {
    guard !address.isEmpty else { return nil }
    let full = address.contains("://") ? address : "http://\(address)"
    guard var parts = URLComponents(string: full), ["http", "https"].contains(parts.scheme), parts.host?.isEmpty == false else { return nil }
    if parts.port == nil, parts.scheme == "http" { parts.port = 47865 }
    if parts.path.isEmpty || parts.path == "/" { parts.path = "/style.yaml" }
    return parts.url
  }

  private struct File: Decodable {
    var style: KeyboardStyle?
    var toolbar: KeyboardToolbarConfiguration?
    var keyboard: KeyboardConfiguration?
    var swipe: KeyboardSwipeConfiguration?
    var keyboards: [Keyboard]?
  }

  static func parse(_ text: String) throws -> (style: KeyboardStyle, configuration: HamsterConfiguration) {
    let file = try YAMLDecoder().decode(File.self, from: text)
    return (file.style ?? KeyboardStyle(), HamsterConfiguration(toolbar: file.toolbar, keyboard: file.keyboard, swipe: file.swipe, keyboards: file.keyboards))
  }

  /// 手机上的配置 → 皮肤 → 样式，后面的盖过前面的。读不懂的文件整份不用
  static func apply(_ text: String?, to base: HamsterConfiguration?, skin: Skin? = nil) -> HamsterConfiguration? {
    let saved = text.flatMap { try? parse($0) }
    KeyboardStyle.current = (saved?.style ?? KeyboardStyle()).filled(with: skin?.style)
    AssistantClient.promptTemplate = KeyboardStyle.current.translatePrompt
    var result = base
    for patch in [skin?.patch, saved?.configuration].compactMap({ $0 }) {
      result = (try? result?.merge(with: patch, uniquingKeysWith: { _, new in new })) ?? result
    }
    return result
  }

  /// 检查并保存，读不懂就报错
  public static func save(_ text: String) throws {
    do { _ = try parse(text) } catch { throw LiveStyleError.format }
    saved = text
  }

  /// 下载并检查，读得懂才保存。返回内容有没有变
  public static func refresh() async throws -> Bool {
    guard let url = url(for: address) else { throw LiveStyleError.address }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
    request.httpMethod = "GET"
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 500_000, let text = String(data: data, encoding: .utf8) else { throw LiveStyleError.reply }
    guard text != saved else { return false }
    do { _ = try parse(text) } catch { throw LiveStyleError.format }
    saved = text
    return true
  }
}

enum LiveStyleError: LocalizedError {
  case address, reply, format

  var errorDescription: String? {
    switch self {
    case .address: return "地址不对"
    case .reply: return "连上了，但没拿到样式文件"
    case .format: return "样式文件的格式有错，没有使用"
    }
  }
}
