//
//  JournalFont.swift
//
//  Journal：Fontourist（Hans Gerhard Meier）的手写字体，个人和商业使用都免费。
//  作者没说可以转发，所以安装包里不带，第一次选用时从作者的网站下载。
//

import Foundation
import ZIPFoundation

public enum JournalFont {
  static let page = URL(string: "https://www.fontourist.com/font/journal/")!
  static let files = ["Journal-Regular.otf", "Journal-Bold.otf"]
  /// 不和自己导入的字体混在一起
  static var folder: URL { KeyboardFonts.folder.appendingPathComponent("Journal", isDirectory: true) }

  /// 自己导入过 Journal 就用那份（旧版的 q 下面带一横），否则用下载好的
  static var installed: [URL] {
    let own = KeyboardFonts.importedFiles.filter { KeyboardFonts.names(in: $0)?.family.hasPrefix("Journal") == true }
    return own.isEmpty ? files.map(folder.appendingPathComponent).filter { FileManager.default.fileExists(atPath: $0.path) } : own
  }

  /// 下载地址带着会过期的编号，每次都要从网页里现找
  static func link(in html: String) -> URL? {
    guard let range = html.range(of: #"https://www\.fontourist\.com/?\?fontourist_download=\d+(&|&amp;|&#0?38;)nonce=\w+"#, options: .regularExpression) else { return nil }
    return URL(string: html[range].replacingOccurrences(of: "&(amp|#0?38);", with: "&", options: .regularExpression))
  }

  static func unpack(_ data: Data, to folder: URL) throws {
    let archive = try Archive(data: data, accessMode: .read)
    var found: [String: Data] = [:]
    for name in files {
      guard let entry = archive.first(where: { ($0.path as NSString).lastPathComponent == name && !$0.path.hasPrefix("__MACOSX") }), entry.uncompressedSize < 5_000_000 else { continue }
      var content = Data()
      _ = try archive.extract(entry) { content.append($0) }
      found[name] = content
    }
    guard found[files[0]] != nil else { throw MCPError("作者网站上的字体包变了") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, content) in found { try content.write(to: folder.appendingPathComponent(name), options: .atomic) }
    guard KeyboardFonts.names(in: folder.appendingPathComponent(files[0])) != nil else {
      try? FileManager.default.removeItem(at: folder)
      throw MCPError("下载到的不是字体")
    }
  }

  static func download(_ session: URLSession = .shared) async throws {
    let (html, _) = try await session.data(for: URLRequest(url: page, timeoutInterval: 20))
    guard let link = link(in: String(decoding: html, as: UTF8.self)) else { throw MCPError("作者网站改版了，没找到下载") }
    let (data, response) = try await session.data(for: URLRequest(url: link, timeoutInterval: 60))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPError("作者网站没有回应") }
    try unpack(data, to: folder)
  }
}
