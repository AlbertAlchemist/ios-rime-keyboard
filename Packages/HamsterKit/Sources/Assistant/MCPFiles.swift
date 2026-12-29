//
//  MCPFiles.swift
//
//  MCP 的文件工具。只能在给定的几个目录里活动，覆盖和删除前先备份。
//

import Foundation

public struct MCPFiles {
  /// 对外的名字 → 实际目录
  private let roots: [String: URL]
  private let backup: URL
  private let allowsPersonalData: () -> Bool
  /// 写、移动、删除之后调用，带上对外的路径
  private let onChange: (String) -> Void

  public init(roots: [String: URL], backup: URL, allowsPersonalData: @escaping () -> Bool, onChange: @escaping (String) -> Void = { _ in }) {
    self.onChange = onChange
    self.roots = roots.merging(["backup": backup]) { own, _ in own }
    self.backup = backup
    self.allowsPersonalData = allowsPersonalData
  }

  /// 打字习惯、用户词库、剪贴板历史
  static func isPersonal(_ path: String) -> Bool {
    path.lowercased().split(separator: "/").contains {
      $0.contains("userdb") || $0.contains("habit.txt") || $0.hasPrefix("clipboard") || $0 == "sync" || $0.hasPrefix("user.yaml") || $0.contains("user_dict") || $0.hasPrefix("custom_phrase")
    }
  }

  func url(_ path: String) throws -> URL {
    let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard let first = parts.first, let root = roots[first] else {
      throw MCPError("路径要以这些目录开头：\(roots.keys.sorted().joined(separator: "、"))")
    }
    guard !parts.contains(".."), !parts.contains(".") else { throw MCPError("路径里不能有 . 或 ..") }
    guard allowsPersonalData() || !Self.isPersonal(path) else { throw MCPError("这是打字记录，要先在手机 App 的「MCP」页打开对应的开关") }
    let target = parts.dropFirst().reduce(root) { $0.appendingPathComponent($1) }
    // 链接不能指到外面去
    let base = root.resolvingSymlinksInPath().standardizedFileURL.path, real = target.resolvingSymlinksInPath().standardizedFileURL.path
    guard real == base || real.hasPrefix(base + "/") else { throw MCPError("路径超出范围") }
    return target
  }

  /// 覆盖或删除前留一份，返回备份的路径
  private func save(_ path: String, _ source: URL) throws -> String? {
    guard !path.hasPrefix("backup"), FileManager.default.fileExists(atPath: source.path) else { return nil }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
    let relative = "\(formatter.string(from: Date()))/\(path)"
    let target = backup.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: target)
    return "backup/" + relative
  }

  private func writable(_ path: String) throws -> URL {
    let url = try url(path)
    guard path.split(separator: "/").count > 1 else { throw MCPError("不能对整个目录这样做") }
    return url
  }

  public var tools: [MCPTool] {
    [
      MCPTool("list_files", "列出目录里的文件。不带路径时列出可用的目录：rime 是词库和方案，shared 是自带的公共文件，keyboard 是键盘正在用的那份，logs 是部署日志，skins 是皮肤（一个文件夹一个），fonts 是导入的字体文件，backup 是自动备份", ["path?": "目录，如 rime 或 rime/cn_dicts", "recursive?!": "连子目录一起列"], isReadOnly: true) { arguments in
        guard let path = arguments["path"] as? String, !path.isEmpty else { return roots.keys.sorted().joined(separator: "\n") }
        let folder = try url(path)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let deep = arguments["recursive"] as? Bool ?? false
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: deep ? [] : [.skipsSubdirectoryDescendants]) else { throw MCPError("打不开这个目录") }
        var lines: [String] = []
        let base = folder.standardizedFileURL.pathComponents.count
        for case let item as URL in items {
          let name = item.standardizedFileURL.pathComponents.dropFirst(base).joined(separator: "/")
          guard allowsPersonalData() || !Self.isPersonal(name) else { continue }
          guard lines.count < 2000 else { lines.append("……太多了，请列更小的目录"); break }
          let values = try? item.resourceValues(forKeys: Set(keys))
          let date = values?.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? ""
          lines.append(values?.isDirectory == true ? name + "/" : "\(name)\t\(values?.fileSize ?? 0)\t\(date)")
        }
        return lines.isEmpty ? "空的" : lines.sorted().joined(separator: "\n")
      },
      MCPTool("read_file", "读文件。文字按行读，大文件用 offset 和 limit 分段；二进制文件用 base64", ["path": "文件路径", "offset?#": "从第几行开始，1 起", "limit?#": "最多几行，默认 2000", "base64?!": "以 base64 返回整个文件"], isReadOnly: true) { arguments in
        let data = try Data(contentsOf: url(arguments.text("path")), options: .mappedIfSafe)
        if arguments["base64"] as? Bool == true {
          guard data.count <= 20_000_000 else { throw MCPError("文件超过 20 MB") }
          return data.base64EncodedString()
        }
        guard let text = String(data: data, encoding: .utf8) else { throw MCPError("不是 UTF-8 文字，请用 base64") }
        let start = max(1, arguments["offset"] as? Int ?? 1), limit = max(1, arguments["limit"] as? Int ?? 2000)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let part = lines.dropFirst(start - 1).prefix(limit).joined(separator: "\n")
        return start == 1 && lines.count <= limit ? part : "（共 \(lines.count) 行，从第 \(start) 行起）\n" + part
      },
      MCPTool("search_files", "在目录里的文字文件中查找，返回文件名、行号和那一行", ["path": "目录或文件", "text": "要找的文字，按原样匹配", "limit?#": "最多几条，默认 100"], isReadOnly: true) { arguments in
        let path = try arguments.text("path"), text = try arguments.text("text"), folder = try url(path)
        guard !text.isEmpty else { throw MCPError("要找的文字是空的") }
        let limit = min(max(1, arguments["limit"] as? Int ?? 100), 1000)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) else { throw MCPError("没有这个文件") }
        let files = isFolder.boolValue ? (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []) : [folder]
        let base = isFolder.boolValue ? folder.standardizedFileURL.pathComponents.count : folder.standardizedFileURL.pathComponents.count - 1
        var found: [String] = []
        for file in files where ["yaml", "txt", "lua", "json", "log", "md"].contains(file.pathExtension) {
          let name = file.standardizedFileURL.pathComponents.dropFirst(base).joined(separator: "/")
          guard allowsPersonalData() || !Self.isPersonal(name) else { continue }
          autoreleasepool {
            guard let content = try? String(contentsOf: file, encoding: .utf8), content.contains(text) else { return }
            for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains(text) {
              guard found.count < limit else { return }
              found.append("\(name):\(index + 1): \(line.prefix(300))")
            }
          }
          if found.count >= limit { break }
        }
        return found.isEmpty ? "没找到" : found.joined(separator: "\n")
      },
      MCPTool("write_file", "写文件，没有就新建。覆盖前自动备份。大文件可以分几次用 append 接着写", ["path": "文件路径", "content": "内容", "base64?!": "内容是 base64", "append?!": "接在末尾，不覆盖"]) { arguments in
        let path = try arguments.text("path"), content = try arguments.text("content"), target = try writable(path)
        defer { onChange(path) }
        guard let data = arguments["base64"] as? Bool == true ? Data(base64Encoded: content) : Data(content.utf8) else { throw MCPError("base64 不对") }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if arguments["append"] as? Bool == true, let handle = try? FileHandle(forWritingTo: target) {
          defer { try? handle.close() }
          try handle.seekToEnd()
          try handle.write(contentsOf: data)
          return "已接上 \(data.count) 字节"
        }
        let saved = try save(path, target)
        try data.write(to: target, options: .atomic)
        return "已写入 \(data.count) 字节" + (saved.map { "，原来的在 \($0)" } ?? "")
      },
      MCPTool("edit_file", "把文件里的一段文字换成另一段。原文必须只出现一次。改之前自动备份", ["path": "文件路径", "old": "原来的文字", "new": "换成的文字"]) { arguments in
        let path = try arguments.text("path"), old = try arguments.text("old"), new = try arguments.text("new"), target = try writable(path)
        defer { onChange(path) }
        let content = try String(contentsOf: target, encoding: .utf8)
        let count = old.isEmpty ? 0 : content.components(separatedBy: old).count - 1
        guard count == 1 else { throw MCPError(count == 0 ? "没找到原来的文字" : "原来的文字出现了 \(count) 次，请多带一些上下文") }
        let saved = try save(path, target)
        try content.replacingOccurrences(of: old, with: new).write(to: target, atomically: true, encoding: .utf8)
        return "已修改，原来的在 \(saved ?? "")"
      },
      MCPTool("move_file", "移动、改名或从备份恢复。目标已有文件时先备份它", ["from": "原来的路径", "to": "新的路径", "copy?!": "保留原来的，只复制"]) { arguments in
        let source = try arguments.text("from"), from = try writable(source), path = try arguments.text("to"), to = try writable(path)
        defer { [source, path].forEach(onChange) }
        guard FileManager.default.fileExists(atPath: from.path) else { throw MCPError("没有这个文件") }
        guard from.standardizedFileURL != to.standardizedFileURL else { throw MCPError("两个路径一样") }
        let saved = try save(path, to)
        if saved != nil { try FileManager.default.removeItem(at: to) }
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if arguments["copy"] as? Bool == true { try FileManager.default.copyItem(at: from, to: to) } else { try FileManager.default.moveItem(at: from, to: to) }
        return "完成" + (saved.map { "，原来的在 \($0)" } ?? "")
      },
      MCPTool("delete_file", "删除文件或文件夹。先移到备份里，可以恢复；对 backup 里的则是彻底删除", ["path": "路径"]) { arguments in
        let path = try arguments.text("path"), target = try writable(path)
        defer { onChange(path) }
        guard FileManager.default.fileExists(atPath: target.path) else { throw MCPError("没有这个文件") }
        let saved = try save(path, target)
        try FileManager.default.removeItem(at: target)
        return saved.map { "已删除，备份在 \($0)" } ?? "已彻底删除"
      },
    ]
  }
}
