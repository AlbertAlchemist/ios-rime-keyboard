//
//  FrostUpdate.swift
//
//  白霜词库的自动更新：下载官方发布的方案包，只换有变化的文件，不碰个人数据；出问题能退回。
//

import CryptoKit
import Foundation
import ZIPFoundation

public enum FrostUpdate {
  public struct Release: Equatable {
    public var version: String
    public var url: URL
    public var sha256: String
  }

  static let api = URL(string: "https://api.github.com/repos/gaboolic/rime-frost/releases/latest")!
  static let asset = "rime-frost-schemas.zip"
  public static let versionFile = "frost.version"

  // MARK: 哪些不能碰

  /// 打字记录、自定义短语、自己的设置，都不替换
  public static func isPersonal(_ path: String) -> Bool {
    let path = path.lowercased(), name = (path as NSString).lastPathComponent
    let top = path.split(separator: "/").first.map(String.init) ?? ""
    return ["build", "sync", "log", "trash"].contains(top)
      || path.contains("userdb") || path.contains("user_dict") || name.contains("habit")
      || name.contains(".custom.") || name.hasPrefix("custom_phrase")
      || ["user.yaml", "installation.yaml", "hamster.yaml", "user.dict.yaml", versionFile].contains(name)
      // 键盘自己会写的词频调整
      || ["drop_words.lua", "hide_words.lua", "reduce_freq_words.lua"].contains(name)
  }

  // MARK: 查询和下载

  static func parse(_ data: Data) throws -> Release {
    struct Reply: Decodable {
      struct Asset: Decodable { var name: String; var digest: String?; var browser_download_url: URL }
      var tag_name: String
      var assets: [Asset]
    }
    let reply = try JSONDecoder().decode(Reply.self, from: data)
    guard let file = reply.assets.first(where: { $0.name == asset }), let digest = file.digest, digest.hasPrefix("sha256:"),
          file.browser_download_url.absoluteString.hasPrefix("https://github.com/gaboolic/rime-frost/") else { throw Problem("官方还没放出方案包") }
    return Release(version: reply.tag_name, url: file.browser_download_url, sha256: String(digest.dropFirst(7)))
  }

  public static func latest(_ session: URLSession = .shared) async throws -> Release {
    let (data, response) = try await session.data(for: URLRequest(url: api, timeoutInterval: 20))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("GitHub 没有回应") }
    return try parse(data)
  }

  /// 装着的版本；以前手动放进来的没有记录，返回空
  public static func installed(in folder: URL) -> String {
    let text = try? String(contentsOf: folder.appendingPathComponent(versionFile), encoding: .utf8)
    return text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  /// 下载、核对校验值、解压，返回解压后的目录
  public static func download(_ release: Release, session: URLSession = .shared) async throws -> URL {
    let (file, response) = try await session.download(for: URLRequest(url: release.url, timeoutInterval: 60))
    defer { try? FileManager.default.removeItem(at: file) }
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("词库没下载成") }
    return try await Task.detached {
      guard try checksum(file) == release.sha256 else { throw Problem("词库的校验值不对") }
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("frost-\(UUID().uuidString)")
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.unzipItem(at: file, to: folder)
      } catch {
        try? FileManager.default.removeItem(at: folder)
        throw error
      }
      return folder
    }.value
  }

  static func checksum(_ file: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hash = SHA256()
    while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { hash.update(data: part) }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  // MARK: 替换和退回

  /// 只换有变化的，旧的先挪到 backup。返回换了几个
  @discardableResult
  public static func apply(_ source: URL, version: String, to folder: URL, backup: URL) throws -> Int {
    let files = FileManager.default
    guard files.fileExists(atPath: source.appendingPathComponent("rime_frost.schema.yaml").path) else { throw Problem("方案包的内容不对") }
    try? files.removeItem(at: backup)
    try files.createDirectory(at: backup, withIntermediateDirectories: true)
    var added: [String] = [], count = 0
    // 中途被打断也能退回：先写好清单再动文件
    let changes = try paths(in: source).filter { path in
      !isPersonal(path) && !files.contentsEqual(atPath: source.appendingPathComponent(path).path, andPath: folder.appendingPathComponent(path).path)
    }
    for path in changes where !files.fileExists(atPath: folder.appendingPathComponent(path).path) { added.append(path) }
    try JSONEncoder().encode(added).write(to: backup.appendingPathComponent(addedList), options: .atomic)
    for path in changes + [versionFile] {
      let old = folder.appendingPathComponent(path), kept = backup.appendingPathComponent("files/" + path)
      if files.fileExists(atPath: old.path) {
        try files.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: old, to: kept)
      }
      if path == versionFile {
        try Data(version.utf8).write(to: old, options: .atomic)
      } else {
        try files.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.copyItem(at: source.appendingPathComponent(path), to: old)
        count += 1
      }
    }
    return count
  }

  /// 退回更新前的样子
  public static func restore(_ backup: URL, to folder: URL) throws {
    let files = FileManager.default
    if let data = try? Data(contentsOf: backup.appendingPathComponent(addedList)), let added = try? JSONDecoder().decode([String].self, from: data) {
      for path in added where !isPersonal(path) { try? files.removeItem(at: folder.appendingPathComponent(path)) }
    }
    try? files.removeItem(at: folder.appendingPathComponent(versionFile))
    let kept = backup.appendingPathComponent("files")
    if files.fileExists(atPath: kept.path) {
      for path in try paths(in: kept) {
        let target = folder.appendingPathComponent(path)
        try? files.removeItem(at: target)
        try files.copyItem(at: kept.appendingPathComponent(path), to: target)
      }
    }
    try files.removeItem(at: backup)
  }

  private static let addedList = "added.json"

  private static func paths(in folder: URL) throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter {
      var isFolder: ObjCBool = false
      FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path, isDirectory: &isFolder)
      return !isFolder.boolValue
    }.sorted()
  }

  public struct Problem: LocalizedError {
    public var errorDescription: String?
    public init(_ text: String) { errorDescription = text }
  }
}
