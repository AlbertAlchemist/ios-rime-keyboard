//
//  WanxiangModel.swift
//
//  万象语言模型（amzxyz，CC BY 4.0）：帮整句拼音选对字。不随安装包，由用户在 App 里下载。
//  启用时只在方案的 .custom.yaml 里加几行带标记的设置，关掉时原样拿走。
//

import Foundation

public enum WanxiangModel {
  public static let name = "wanxiang-lts-zh-hans"
  public static let file = name + ".gram"
  /// 两处是同一个文件，前一个连不上就用后一个
  public static let urls = [
    URL(string: "https://github.com/amzxyz/rime-wanxiang-data/releases/download/LTS/\(file)")!,
    URL(string: "https://cnb.cool/amzxyz/rime-wanxiang/-/releases/download/model/\(file)")!,
  ]
  static let api = URL(string: "https://api.github.com/repos/amzxyz/rime-wanxiang-data/releases/tags/LTS")!

  // MARK: 下载的文件

  /// 官方公布的校验值；GitHub 连不上时返回空
  public static func checksum(_ session: URLSession = .shared) async -> String? {
    guard let (data, response) = try? await session.data(for: URLRequest(url: api, timeoutInterval: 15)),
          (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return parse(data)
  }

  static func parse(_ data: Data) -> String? {
    struct Reply: Decodable {
      struct Asset: Decodable { var name: String; var digest: String? }
      var assets: [Asset]
    }
    guard let digest = (try? JSONDecoder().decode(Reply.self, from: data))?.assets.first(where: { $0.name == file })?.digest,
          digest.hasPrefix("sha256:") else { return nil }
    return String(digest.dropFirst(7))
  }

  /// 核对后放进方案目录
  public static func install(_ source: URL, checksum: String?, in folder: URL) throws {
    let handle = try FileHandle(forReadingFrom: source)
    let head = try handle.read(upToCount: 14)
    try handle.close()
    guard head == Data("Rime::Grammar/".utf8) else { throw FrostUpdate.Problem("下载到的不是语言模型") }
    if let checksum { guard try FrostUpdate.checksum(source) == checksum else { throw FrostUpdate.Problem("模型的校验值不对，请重新下载") } }
    var target = folder.appendingPathComponent(file)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.moveItem(at: source, to: target)
    // 随时能重新下载，不占 iCloud 备份
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? target.setResourceValues(values)
  }

  public static func isDownloaded(in folder: URL) -> Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path)
  }

  // MARK: 开和关

  static let settings = [
    ("grammar/language", name), ("grammar/non_collocation_penalty", "-4"), ("grammar/collocation_max_length", "5"),
    ("grammar/collocation_min_length", "2"), ("grammar/collocation_penalty", "-14"),
    ("translator/contextual_suggestions", "true"), ("translator/max_homophones", "4"), ("translator/max_homographs", "2"),
  ]
  /// 加进去的行都以它结尾；原来就有的同名设置在前面加上 kept，先停用
  private static let added = "  # 万象开关"
  private static let kept = "# 万象开关停用 | "

  public static func isOn(_ schemas: [String], in folder: URL) -> Bool {
    isDownloaded(in: folder) && schemas.contains { (try? read(custom($0, folder)))?.contains(added) == true }
  }

  /// 给用拼音的方案加上设置，返回改了哪几个
  @discardableResult
  public static func turnOn(_ schemas: [String], in folder: URL) throws -> [String] {
    let usable = schemas.filter {
      let text = (try? read(folder.appendingPathComponent("\($0).schema.yaml"))) ?? ""
      return text.contains("script_translator") && text.contains("\ntranslator:")
    }
    guard !usable.isEmpty else { throw FrostUpdate.Problem("现在用的输入方案不是整句拼音，用不上语言模型") }
    for schema in usable {
      let url = custom(schema, folder)
      let text = FileManager.default.fileExists(atPath: url.path) ? try read(url) : ""
      try write(adding(to: text), to: url)
    }
    return usable
  }

  /// 所有方案都还原，换过方案也不会漏
  public static func turnOff(in folder: URL) throws {
    for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".custom.yaml") {
      let url = folder.appendingPathComponent(name)
      guard let text = try? read(url), text.contains(added) else { continue }
      let old = removing(from: text)
      if old.isEmpty { try FileManager.default.removeItem(at: url) } else { try write(old, to: url) }
    }
  }

  static func adding(to text: String) -> String {
    var lines = removing(from: text).components(separatedBy: "\n")
    let patch = lines.firstIndex { $0.hasPrefix("patch:") && $0.dropFirst(6).trimmingCharacters(in: .whitespaces.union(["\r"])).prefix(1).allSatisfy { $0 == "#" } }
    var indent = "  "
    if let patch {
      let items = lines.indices.filter {
        let line = lines[$0].trimmingCharacters(in: .whitespacesAndNewlines)
        return $0 > patch && !line.isEmpty && !line.hasPrefix("#")
      }
      if let first = items.first, lines[first].hasPrefix(" ") { indent = String(lines[first].prefix { $0 == " " }) }
      for index in items where settings.contains(where: { key, _ in ["", "\"", "'"].contains { lines[index].hasPrefix("\(indent)\($0)\(key)\($0):") } }) {
        lines[index] = kept + lines[index]
      }
    }
    let new = settings.map { "\(indent)\"\($0)\": \($1)\(added)" }
    if let patch { lines.insert(contentsOf: new, at: patch + 1) } else { lines.insert(contentsOf: ["patch:\(added)"] + new, at: 0) }
    return lines.joined(separator: "\n")
  }

  static func removing(from text: String) -> String {
    text.components(separatedBy: "\n").filter { !$0.hasSuffix(added) }
      .map { $0.hasPrefix(kept) ? String($0.dropFirst(kept.count)) : $0 }.joined(separator: "\n")
  }

  private static func custom(_ schema: String, _ folder: URL) -> URL { folder.appendingPathComponent("\(schema).custom.yaml") }
  /// 引擎按修改时间判断要不要重新部署，只精确到秒。一秒内连着开关也要让它看出来变了
  private static func write(_ text: String, to url: URL) throws {
    func time() -> Date? { try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }
    let old = time()
    try Data(text.utf8).write(to: url, options: .atomic)
    if let old, let new = time(), Int(new.timeIntervalSince1970) <= Int(old.timeIntervalSince1970) {
      try FileManager.default.setAttributes([.modificationDate: old.addingTimeInterval(1)], ofItemAtPath: url.path)
    }
  }
  private static func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
}
