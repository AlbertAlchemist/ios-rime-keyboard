//
//  KeyboardFonts.swift
//
//  按键上的字用什么字体：原版、Journal、系统自带和苹果提供下载的字体、自己导入的字体文件。
//  只管按键，候选词、工具栏和 App 的页面不变。导入的字体放进共享的 Fonts 文件夹就会自动出现在列表里。
//

import CoreText
import UIKit

public enum KeyboardFonts {
  public struct Choice: Identifiable, Equatable {
    public var id: String
    public var title: String
    /// 苹果的可下载字体：下载好了没有。其他的都是 true
    public var isReady = true

    public init(id: String, title: String, isReady: Bool = true) {
      self.id = id
      self.title = title
      self.isReady = isReady
    }
  }

  public static let system = "system"
  /// 手写字体，见 JournalFont
  public static let journal = "journal"
  /// New York 配宋体，像书里的正文
  public static let serif = "serif"
  public static let rounded = "rounded"

  public static let builtIn = [system, journal, serif, rounded]

  private static var store: UserDefaults { .hamster }

  /// 自己选的字体，nil 表示跟着皮肤，皮肤没指定就用原版
  public static var selected: String? {
    get { store.string(forKey: "appearance.font") }
    set {
      store.set(newValue, forKey: "appearance.font")
      clearCache()
    }
  }

  /// 正在用的皮肤指定的字体
  public static var skin: String? { didSet { if skin != oldValue { clearCache() } } }
  public static var active: String { selected ?? skin ?? system }

  // MARK: - 造字体

  private static var cache: [String: UIFont] = [:]
  private static let lock = NSLock()

  private static func clearCache() {
    lock.lock()
    cache.removeAll()
    lock.unlock()
  }

  /// 没有对应字的，系统会自动用原版补上
  public static func font(ofSize size: CGFloat, weight: UIFont.Weight = .regular, id: String? = nil) -> UIFont {
    let id = id ?? active
    let original = UIFont.systemFont(ofSize: size, weight: weight)
    guard id != system else { return original }
    let key = "\(id)|\(size)|\(weight.rawValue)"
    lock.lock()
    defer { lock.unlock() }
    if let font = cache[key] { return font }
    let font = descriptor(id, original, weight).map { fitted($0, id, original, weight) } ?? original
    cache[key] = font
    return font
  }

  /// 换字体，大小和粗细照旧
  public static func font(like original: UIFont) -> UIFont {
    guard active != system else { return original }
    let traits = original.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
    return font(ofSize: original.pointSize, weight: (traits?[.weight] as? CGFloat).map(UIFont.Weight.init(rawValue:)) ?? .regular)
  }

  /// 手写体的小写字母常常很小，放大到看得清；补上的汉字缩回来，保持原来的大小
  private static func fitted(_ found: UIFontDescriptor, _ id: String, _ original: UIFont, _ weight: UIFont.Weight) -> UIFont {
    let size = original.pointSize, font = UIFont(descriptor: found, size: size)
    let ratio = font.xHeight / original.xHeight
    guard ratio < 0.8, !hasChinese(font) else { return font }
    let scale = min(1.4, 0.8 / ratio)
    let partner = needed(id).flatMap { isInstalled($0) && id == journal ? $0 : nil } ?? "PingFang SC"
    let small = NSValue(cgAffineTransform: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    return UIFont(descriptor: found.addingAttributes([.cascadeList: [family(partner, weight).addingAttributes([.matrix: small])]]), size: size * scale)
  }

  private static var longTails: [String: Bool] = [:]

  /// 字母的尾巴是不是比字体自己写的行高还长
  public static func hasLongTails(_ font: UIFont) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if let known = longTails[font.fontName] { return known }
    var characters = Array("gjpqy".utf16), glyphs = [CGGlyph](repeating: 0, count: 5)
    CTFontGetGlyphsForCharacters(font as CTFont, &characters, &glyphs, 5)
    let isLong = CTFontGetBoundingRectsForGlyphs(font as CTFont, .horizontal, glyphs, nil, 5).minY < font.descender - font.pointSize * 0.02
    longTails[font.fontName] = isLong
    return isLong
  }

  private static func hasChinese(_ font: UIFont) -> Bool {
    var character = Array("换".utf16), glyph = CGGlyph()
    return CTFontGetGlyphsForCharacters(font as CTFont, &character, &glyph, 1)
  }

  private static func descriptor(_ id: String, _ original: UIFont, _ weight: UIFont.Weight) -> UIFontDescriptor? {
    switch id {
    case serif: return original.fontDescriptor.withDesign(.serif)?.addingAttributes([.cascadeList: [family("Songti SC", weight)]])
    case rounded: return original.fontDescriptor.withDesign(.rounded)?.addingAttributes([.cascadeList: [family("Yuanti SC", weight)]])
    default:
      guard let name = familyName(id) else { return nil }
      let found = family(name, weight)
      // 没下载好或文件被删了，系统会换成别的字体，不如直接用原版
      guard UIFont(descriptor: found, size: 12).familyName == name else { return nil }
      return found
    }
  }

  private static func family(_ name: String, _ weight: UIFont.Weight) -> UIFontDescriptor {
    UIFontDescriptor(fontAttributes: [.family: name, .traits: [UIFontDescriptor.TraitKey.weight: weight]])
  }

  private static func isInstalled(_ name: String) -> Bool { UIFont(descriptor: family(name, .regular), size: 12).familyName == name }

  /// Journal、"family:字体族" 或 "file:文件名"
  private static func familyName(_ id: String) -> String? {
    if id == journal {
      let files = JournalFont.installed
      files.forEach(register)
      return files.first.flatMap(names(in:))?.family
    }
    if id.hasPrefix("family:") { return String(id.dropFirst(7)) }
    guard id.hasPrefix("file:") else { return nil }
    let url = folder.appendingPathComponent(String(id.dropFirst(5)))
    register(url)
    return names(in: url)?.family
  }

  // MARK: - 列表

  /// 苹果提供下载的字体，系统以后加了新的会自动出现
  public static func downloadable(chinese: Bool) -> [Choice] {
    var found: [String: Choice] = [:]
    for item in downloadableDescriptors() where isFor(chinese ? "zh" : "en", item) {
      guard let family = CTFontDescriptorCopyAttribute(item, kCTFontFamilyNameAttribute) as? String else { continue }
      let title = CTFontDescriptorCopyLocalizedAttribute(item, kCTFontFamilyNameAttribute, nil) as? String ?? family
      let isReady = CTFontDescriptorCopyAttribute(item, kCTFontDownloadedAttribute) as? Bool ?? false
      let old = found[family]
      found[family] = Choice(id: "family:\(family)", title: title, isReady: isReady || old?.isReady == true)
    }
    // 简体的排前面
    func isTraditional(_ item: Choice) -> Bool { ["TC", "HK", " MO"].contains { item.id.hasSuffix($0) } }
    return found.values.sorted { isTraditional($0) != isTraditional($1) ? isTraditional($1) : $0.title.localizedCompare($1.title) == .orderedAscending }
  }

  /// 系统自带的英文字体，不含符号和别的文字
  public static func installed() -> [Choice] {
    UIFont.familyNames.filter { !$0.hasPrefix(".") && isFor("en", UIFontDescriptor(fontAttributes: [.family: $0]) as CTFontDescriptor) }.sorted().map { Choice(id: "family:\($0)", title: $0) }
  }

  /// 是不是为这种语言设计的。没下载的字体只有这一项，公开的 kCTFontLanguagesAttribute 是空的
  private static func isFor(_ language: String, _ item: CTFontDescriptor) -> Bool {
    (CTFontDescriptorCopyAttribute(item, "NSCTFontDesignLanguagesAttribute" as CFString) as? [String] ?? []).contains { $0.hasPrefix(language) }
  }

  /// 共享文件夹里的字体文件
  public static func imported() -> [Choice] {
    importedFiles.compactMap { url in names(in: url).map { Choice(id: "file:\(url.lastPathComponent)", title: $0.title) } }
  }

  static var importedFiles: [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return files.filter { ["ttf", "otf", "ttc"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  public static func title(_ id: String) -> String {
    switch id {
    case system: return "原版"
    case journal: return "Journal"
    case serif: return "衬线"
    case rounded: return "圆体"
    default:
      if id.hasPrefix("file:") { return names(in: folder.appendingPathComponent(String(id.dropFirst(5))))?.title ?? "字体文件不见了" }
      let family = String(id.dropFirst(7))
      return known(family).flatMap { CTFontDescriptorCopyLocalizedAttribute($0, kCTFontFamilyNameAttribute, nil) as? String } ?? family
    }
  }

  public static func exists(_ id: String) -> Bool {
    builtIn.contains(id) || imported().contains { $0.id == id } || id.hasPrefix("family:") && (known(String(id.dropFirst(7))) != nil || UIFont.familyNames.contains(String(id.dropFirst(7))))
  }

  // MARK: - 苹果的可下载字体

  /// 查一次要几十毫秒，名单很少变；只有「下载了没有」要现查
  private static let knownDescriptors = downloadableDescriptors()
  private static func known(_ family: String) -> CTFontDescriptor? {
    knownDescriptors.first { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String == family }
  }

  private static func downloadableDescriptors() -> [CTFontDescriptor] {
    let query = CTFontDescriptorCreateWithAttributes([kCTFontDownloadableAttribute: true] as CFDictionary)
    return CTFontDescriptorCreateMatchingFontDescriptors(query, NSSet(object: kCTFontDownloadableAttribute) as CFSet) as? [CTFontDescriptor] ?? []
  }

  /// 这个选项要用到哪个可下载的字体族
  private static func needed(_ id: String) -> String? {
    switch id {
    case journal: return "HanziPen SC"
    case serif: return "Songti SC"
    case rounded: return "Yuanti SC"
    default: return id.hasPrefix("family:") ? String(id.dropFirst(7)) : nil
    }
  }

  public static func needsDownload(_ id: String) -> Bool {
    if id == journal, JournalFont.installed.isEmpty { return true }
    guard let name = needed(id) else { return false }
    return !isInstalled(name) && known(name) != nil
  }

  /// 没下载的下载好，手机上点了才调用。Journal 的字母在作者网站上，汉字和其他字体由苹果提供
  @MainActor
  public static func fetch(_ id: String, progress: @escaping (Double) -> Void = { _ in }) async throws {
    if id == journal, JournalFont.installed.isEmpty {
      do { try await JournalFont.download() } catch {
        throw MCPError("Journal 没下载成：\(error.localizedDescription)。也可以把字体文件导入进来，再选 Journal")
      }
      clearCache()
    }
    let isReady = await withCheckedContinuation { reply in prepare(id, download: true, progress: progress) { reply.resume(returning: $0) } }
    // 字母有了就能用，汉字没下成先用原版
    guard isReady || id == journal else { throw MCPError("「\(title(id))」没下载成，连上网再点一次") }
  }

  /// 让系统备好苹果的字体。下载过的马上就好；download 为 false 时没下载过就作罢。结果在主线程返回
  public static func prepare(_ id: String, download: Bool, progress: @escaping (Double) -> Void = { _ in }, done: @escaping (Bool) -> Void) {
    guard let name = needed(id), needsDownload(id) else { return done(true) }
    let items = downloadableDescriptors().filter { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String == name }
    CTFontDescriptorMatchFontDescriptorsWithProgressHandler(items as CFArray, nil) { state, info in
      switch state {
      case .willBeginDownloading: return download
      case .downloading:
        let percent = (info as NSDictionary)[kCTFontDescriptorMatchingPercentage] as? Double ?? 0
        DispatchQueue.main.async { progress(percent / 100) }
      case .didFinish:
        DispatchQueue.main.async {
          clearCache()
          done(!needsDownload(id))
        }
      default: break
      }
      return true
    }
  }

  // MARK: - 导入的字体文件

  public static var folder: URL { FileManager.shareURL.appendingPathComponent("Fonts", isDirectory: true) }

  private static var registered: Set<String> = []

  private static func register(_ url: URL) {
    guard registered.insert(url.path).inserted else { return }
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
  }

  static func names(in url: URL) -> (family: String, title: String)? {
    guard let item = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first,
          let family = CTFontDescriptorCopyAttribute(item, kCTFontFamilyNameAttribute) as? String else { return nil }
    return (family, CTFontDescriptorCopyLocalizedAttribute(item, kCTFontFamilyNameAttribute, nil) as? String ?? family)
  }

  /// 复制进共享文件夹，返回它的编号
  public static func add(_ url: URL) throws -> String {
    guard names(in: url) != nil else { throw MCPError("这不是能用的字体文件") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = folder.appendingPathComponent(url.lastPathComponent)
    if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    try FileManager.default.copyItem(at: url, to: target)
    clearCache()
    return "file:\(target.lastPathComponent)"
  }

  public static func remove(_ id: String) throws {
    guard id.hasPrefix("file:") else { return }
    let url = folder.appendingPathComponent(String(id.dropFirst(5)))
    CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
    registered.remove(url.path)
    try FileManager.default.removeItem(at: url)
    clearCache()
    if selected == id { selected = nil }
  }
}
