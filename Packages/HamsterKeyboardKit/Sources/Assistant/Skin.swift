//
//  Skin.swift
//
//  皮肤：共享文件夹 Skins 里，一个皮肤一个文件夹，skin.yaml 写怎么画，图片放在旁边。
//  改文件就能换样子，不用重装 App。所有项目都可以不写，不写就用原来的。
//

import HamsterKit
import ImageIO
import UIKit
import Yams

public struct Skin: Codable, Equatable {
  /// 颜色都写成 "#RRGGBB" 或 "#RRGGBBAA"，AA 是不透明度
  public struct Colors: Codable, Equatable {
    public var background, key, keyPressed, functionKey, functionKeyPressed: String?
    public var text, textPressed, functionText, swipeText, border, shadow: String?
    public var plate, toolbarIcon, input: String?
    public var candidate, comment, firstCandidate, firstCandidateBackground: String?
    public var bubble, bubbleText: String?
    public init() {}
  }

  public struct Background: Codable, Equatable {
    public var image, imageDark: String?
    /// 图片的不透明度
    public var opacity: Double?
    /// 盖一层黑（正数）或白（负数），让字更清楚，-1...1
    public var dim: Double?
    public init() {}
  }

  public struct KeyImages: Codable, Equatable {
    /// 字母键、功能键、空格、按下时
    public var key, function, space, pressed: String?
    /// 四边各留几点不拉伸，画边框用。不写就是铺满裁掉多余的
    public var slice: Double?
    public init() {}
  }

  public struct Key: Codable, Equatable {
    public var image, pressedImage, color, pressedColor, textColor: String?
    /// 图片里已经画了字，就不再显示原来的字
    public var hidesText: Bool?
    public init() {}
  }

  public struct Haptics: Codable, Equatable {
    /// none、apple、soft、light、default、medium、heavy、custom
    public var style: String?
    /// 强弱 0...1；apple 和 custom 有效
    public var intensity: Double?
    /// 清脆程度 0...1，custom 有效
    public var sharpness: Double?
    public init() {}
  }

  public var name, author, font: String?
  public var background: Background?
  public var colors: Colors?
  /// 深色模式下盖过 colors
  public var dark: Colors?
  public var keyImages: KeyImages?
  /// 单独改某个键：字母、符号写它自己，功能键见 Skin.keyNames，也可以写键上显示的字
  public var keys: [String: Key]?
  public var cornerRadius, borderWidth: Double?
  public var haptics: Haptics?
  public var sound: Bool?

  // 下面几段和 scripts/style.yaml 一样，工具栏、布局、划动都能跟着皮肤换
  public var style: KeyboardStyle?
  public var toolbar: KeyboardToolbarConfiguration?
  public var keyboard: KeyboardConfiguration?
  public var swipe: KeyboardSwipeConfiguration?
  public var keyboards: [Keyboard]?

  public init(name: String? = nil) { self.name = name }

  /// 正在画的键盘用的皮肤，nil 是原版
  public static var current: Skin?
  /// 图片所在的文件夹
  public static var folder: URL?

  public static let keyNames = ["space", "backspace", "shift", "return", "globe", "dismiss", "tab", "emoji", "back"]
}

// MARK: - 读写和检查

public extension Skin {
  static func parse(_ text: String) throws -> Skin {
    do { return try YAMLDecoder().decode(Skin.self, from: text.isEmpty ? "{}" : text) } catch {
      if case let DecodingError.typeMismatch(_, context) = error { throw MCPError("\(context.codingPath.map(\.stringValue).joined(separator: ".")) 的写法不对") }
      throw MCPError("读不懂：\(error)")
    }
  }

  func yaml() throws -> String {
    let encoder = YAMLEncoder()
    encoder.options.allowUnicode = true
    return try encoder.encode(self)
  }

  static func color(_ hex: String?) -> UIColor? { KeyboardStyle.color(hex) }

  static func hex(_ color: UIColor) -> String {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    let values = (alpha > 0.995 ? [red, green, blue] : [red, green, blue, alpha]).map { Int((min(max($0, 0), 1) * 255).rounded()) }
    return "#" + values.map { String(format: "%02X", $0) }.joined()
  }

  /// 写错的地方，给人和 AI 看。空的表示没问题
  static func problems(_ text: String, in folder: URL) -> [String] {
    let skin: Skin
    do { skin = try parse(text) } catch { return [error.localizedDescription] }
    var found: [String] = []
    // 认识的项目编码回去还在，不见了的就是名字写错了
    if let given = try? Yams.load(yaml: text), let known = try? Yams.load(yaml: skin.yaml()) { found += unknown(given, known, "").map { "没有 \($0) 这一项" } }
    for (part, colors) in [("colors", skin.colors), ("dark", skin.dark)] {
      for (name, value) in strings(colors) where KeyboardStyle.color(value) == nil { found.append("\(part).\(name) 的颜色要写成 \"#RRGGBB\" 或 \"#RRGGBBAA\"") }
    }
    var images = [skin.background?.image, skin.background?.imageDark, skin.keyImages?.key, skin.keyImages?.function, skin.keyImages?.space, skin.keyImages?.pressed]
    for (name, key) in skin.keys ?? [:] {
      images += [key.image, key.pressedImage]
      for color in [key.color, key.pressedColor, key.textColor].compactMap({ $0 }) where KeyboardStyle.color(color) == nil { found.append("keys.\(name) 的颜色 \(color) 不对") }
    }
    for image in Set(images.compactMap { $0 }).sorted() where Skin.image(image, in: folder, maxPixels: 16) == nil { found.append("找不到或读不了图片 \(image)") }
    if let style = skin.haptics?.style, !Haptics.styles.contains(style) { found.append("haptics.style 可以是 \(Haptics.styles.joined(separator: "、"))") }
    if let font = skin.font, !KeyboardFonts.exists(font) { found.append("没有字体 \(font)") }
    return found
  }

  private static func strings(_ colors: Colors?) -> [(String, String)] {
    guard let colors = colors else { return [] }
    return Mirror(reflecting: colors).children.compactMap { child in (child.value as? String).map { (child.label ?? "", $0) } }
  }

  private static func unknown(_ given: Any, _ known: Any?, _ path: String) -> [String] {
    if let given = given as? [AnyHashable: Any] {
      let known = known as? [AnyHashable: Any]
      return given.flatMap { key, value -> [String] in
        if value is NSNull { return [] }
        let path = path.isEmpty ? "\(key)" : "\(path).\(key)"
        // 数字写的键名编码后可能变成文字
        guard let match = known?[key] ?? known?[AnyHashable("\(key)")] else { return [path] }
        return unknown(value, match, path)
      }.sorted()
    }
    if let given = given as? [Any], let known = known as? [Any], given.count == known.count {
      return zip(given, known).enumerated().flatMap { unknown($1.0, $1.1, "\(path)[\($0)]") }
    }
    return []
  }
}

public extension Skin.Haptics {
  static let styles = ["none", "apple", "soft", "light", "default", "medium", "heavy", "custom"]

  /// 震一下试试
  func play() {
    AppleKeyHaptics.shared.tune(strength: intensity, sharpness: style == "custom" ? sharpness ?? 0.5 : nil)
    feedback?.trigger()
  }

  internal var feedback: HapticFeedback? {
    switch style {
    case "none": return HapticFeedback.none
    case "apple", "custom": return .appleKey
    case "soft": return .softImpact
    case "light": return .lightImpact
    case "default": return .rigidImpact
    case "medium": return .mediumImpact
    case "heavy": return .heavyImpact
    default: return nil
    }
  }
}

// MARK: - 图片

public extension Skin {
  private static var images: [String: UIImage] = [:]

  /// 键盘能用的内存很少，所以按需要的大小解码，不整张读进来
  static func image(_ name: String?, in folder: URL? = nil, maxPixels: Int) -> UIImage? {
    guard let name = name, !name.isEmpty, !name.contains(".."), let url = (folder ?? Skin.folder)?.appendingPathComponent(name) else { return nil }
    let key = "\(url.path)|\(maxPixels)"
    if let image = images[key] { return image }
    let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels] as [CFString: Any]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    let result = UIImage(cgImage: image, scale: 3, orientation: .up)
    if folder == nil { images[key] = result }
    return result
  }

  static func clearImages() { images.removeAll() }

  func backgroundImage(dark: Bool) -> UIImage? {
    Self.image((dark ? background?.imageDark : nil) ?? background?.image, maxPixels: 1400)
  }

  func keyImage(_ name: String?) -> UIImage? {
    guard let image = Self.image(name, maxPixels: 600), let slice = keyImages?.slice, slice > 0 else { return Self.image(name, maxPixels: 600) }
    return image.resizableImage(withCapInsets: UIEdgeInsets(top: slice, left: slice, bottom: slice, right: slice), resizingMode: .stretch)
  }
}

// MARK: - 套用

extension Skin {
  /// 工具栏、布局这些原来就有的配置；没写就不用叠
  var patch: HamsterConfiguration? {
    guard toolbar != nil || keyboard != nil || swipe != nil || keyboards != nil else { return nil }
    return HamsterConfiguration(toolbar: toolbar, keyboard: keyboard, swipe: swipe, keyboards: keyboards)
  }

  func color(_ path: KeyPath<Colors, String?>, dark isDark: Bool) -> UIColor? {
    KeyboardStyle.color((isDark ? dark?[keyPath: path] : nil) ?? colors?[keyPath: path])
  }

  /// 在原来的配色上盖上皮肤的颜色
  func paint(_ base: HamsterKeyboardColor, dark: Bool) -> HamsterKeyboardColor {
    var result = base
    func set(_ target: WritableKeyPath<HamsterKeyboardColor, UIColor>, _ source: KeyPath<Colors, String?>) {
      if let color = color(source, dark: dark) { result[keyPath: target] = color }
    }
    set(\.backColor, \.background)
    set(\.buttonBackColor, \.key)
    set(\.buttonPressedBackColor, \.keyPressed)
    set(\.buttonFrontColor, \.text)
    set(\.buttonPressedFrontColor, \.text)
    set(\.buttonPressedFrontColor, \.textPressed)
    set(\.buttonSwipeFrontColor, \.swipeText)
    set(\.borderColor, \.border)
    for path in [\HamsterKeyboardColor.candidateTextColor, \.commentTextColor, \.labelColor, \.textColor, \.hilitedCandidateTextColor, \.hilitedCommentTextColor, \.hilitedCandidateLabelColor] { set(path, \.candidate) }
    set(\.textColor, \.input)
    set(\.commentTextColor, \.comment)
    set(\.hilitedCommentTextColor, \.comment)
    set(\.hilitedCandidateTextColor, \.firstCandidate)
    set(\.hilitedCandidateLabelColor, \.firstCandidate)
    set(\.hilitedCandidateBackColor, \.firstCandidateBackground)
    if let radius = cornerRadius { result.cornerRadius = CGFloat(radius) }
    // 名字相同会被当成没变
    result.schemaName += "+skin"
    return result
  }

  func dress(_ style: inout KeyboardButtonStyle, action: KeyboardAction, label: String?, isPressed: Bool, dark: Bool) {
    guard action.buttonBackgroundColorForAllStates == nil else { return }
    let isFunction = action.isFunctionKey
    if isFunction {
      style.backgroundColor = color(isPressed ? \.functionKeyPressed : \.functionKey, dark: dark) ?? style.backgroundColor
      if !isPressed || color(\.textPressed, dark: dark) == nil { style.foregroundColor = color(\.functionText, dark: dark) ?? style.foregroundColor }
    }
    if let color = color(\.shadow, dark: dark) { style.shadow = KeyboardButtonShadowStyle(color: color) }
    if let width = borderWidth { style.border = KeyboardButtonBorderStyle(color: style.border?.color ?? .clear, size: CGFloat(width)) }

    var image = action == .space ? keyImages?.space ?? keyImages?.key : isFunction ? keyImages?.function ?? keyImages?.key : keyImages?.key
    if isPressed { image = keyImages?.pressed ?? image }
    if let key = [action.skinName, label].compactMap({ $0 }).lazy.compactMap({ keys?[$0] }).first {
      if let color = KeyboardStyle.color((isPressed ? key.pressedColor : nil) ?? key.color) {
        style.backgroundColor = color
        image = nil
      }
      style.foregroundColor = KeyboardStyle.color(key.textColor) ?? style.foregroundColor
      image = (isPressed ? key.pressedImage : nil) ?? key.image ?? image
      style.hidesText = key.hidesText ?? false
    }
    style.backgroundImage = keyImage(image)
  }
}

extension KeyboardAction {
  var isFunctionKey: Bool {
    switch self {
    case .character, .characterOfDark, .symbol, .symbolOfDark, .space, .chineseNineGrid, .emoji: return false
    default: return true
    }
  }

  /// 皮肤里用的名字
  var skinName: String? {
    switch self {
    case .character(let text), .characterOfDark(let text): return text.lowercased()
    case .symbol(let symbol), .symbolOfDark(let symbol), .chineseNineGrid(let symbol): return symbol.char.lowercased()
    case .space: return "space"
    case .backspace: return "backspace"
    case .shift: return "shift"
    case .primary: return "return"
    case .nextKeyboard: return "globe"
    case .dismissKeyboard: return "dismiss"
    case .tab: return "tab"
    case .keyboardType(.emojis): return "emoji"
    case .returnLastKeyboard: return "back"
    default: return nil
    }
  }
}

// MARK: - 皮肤文件夹

public enum SkinStore {
  public static var root: URL { FileManager.shareURL.appendingPathComponent("Skins", isDirectory: true) }

  /// 正在用的皮肤的文件夹名，nil 是原版
  public static var current: String? {
    get { UserDefaults.hamster.string(forKey: "appearance.skin") }
    set {
      UserDefaults.hamster.set(newValue, forKey: "appearance.skin")
      AppearanceSignal.post()
    }
  }

  public static func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
  private static func file(_ id: String) -> URL { folder(id).appendingPathComponent("skin.yaml") }

  public static func list() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).filter { FileManager.default.fileExists(atPath: file($0).path) }.sorted()
  }

  public static func text(_ id: String) throws -> String {
    guard list().contains(id) else { throw MCPError("没有皮肤 \(id)") }
    return try String(contentsOf: file(id), encoding: .utf8)
  }

  public static func load(_ id: String) throws -> Skin { try Skin.parse(text(id)) }

  /// 读得懂才存；返回还有哪些小问题
  @discardableResult
  public static func save(_ text: String, as id: String) throws -> [String] {
    guard !id.isEmpty, id.count <= 60, !id.hasPrefix("."), !id.contains("/") else { throw MCPError("皮肤名不能是空的，也不能有 / 或以 . 开头") }
    _ = try Skin.parse(text)
    try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
    try text.write(to: file(id), atomically: true, encoding: .utf8)
    if current == id { AppearanceSignal.post() }
    return Skin.problems(text, in: folder(id))
  }

  public static func save(_ skin: Skin, as id: String) throws { try save(skin.yaml(), as: id) }

  /// 图片缩到够用的大小再存，返回文件名
  public static func add(_ image: UIImage, to id: String, name: String, maxPixels: CGFloat) throws -> String {
    let scale = min(1, maxPixels / max(image.size.width * image.scale, image.size.height * image.scale))
    let size = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    let isOpaque = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.cgImage?.alphaInfo ?? .none)
    guard let data = isOpaque ? small.jpegData(compressionQuality: 0.9) : small.pngData() else { throw MCPError("图片存不了") }
    // 换个名字，免得还显示旧图
    let file = "\(name)-\(UUID().uuidString.prefix(6)).\(isOpaque ? "jpg" : "png")"
    try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
    try data.write(to: folder(id).appendingPathComponent(file))
    return file
  }

  public static func remove(_ id: String) throws {
    try FileManager.default.removeItem(at: folder(id))
    if current == id { current = nil }
  }

  /// 换皮肤，nil 换回原版。皮肤指定了字体的，先听它的
  public static func use(_ id: String?) throws {
    if let id = id, try load(id).font != nil { KeyboardFonts.selected = nil }
    current = id
  }

  /// 没用过的名字
  public static func newName() -> String {
    let used = Set(list())
    return (1...).lazy.map { "皮肤 \($0)" }.first { !used.contains($0) }!
  }

  /// 键盘要画之前调用。皮肤坏了就用原版，不影响打字
  public static func activate() {
    Skin.clearImages()
    let id = current
    Skin.current = id.flatMap { try? load($0) }
    Skin.folder = Skin.current == nil ? nil : id.map(folder)
    KeyboardFonts.skin = Skin.current?.font
  }
}
