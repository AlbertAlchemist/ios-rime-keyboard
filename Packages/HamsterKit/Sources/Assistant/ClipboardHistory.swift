//
//  ClipboardHistory.swift
//
//  剪贴板历史，只存在本机的共享目录里。
//

import Foundation

public struct ClipboardHistory {
  public static let maxCount = 50
  public static let maxLength = 5000

  private let file: URL
  public private(set) var items: [String]

  public init(file: URL = HamsterConstants.sharedContainerURL.appendingPathComponent("clipboard.json")) {
    self.file = file
    let data = try? Data(contentsOf: file)
    self.items = data.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
  }

  public mutating func add(_ text: String) {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= Self.maxLength else { return }
    items.removeAll { $0 == text }
    items.insert(text, at: 0)
    items = Array(items.prefix(Self.maxCount))
    save()
  }

  public mutating func remove(at index: Int) {
    guard items.indices.contains(index) else { return }
    items.remove(at: index)
    save()
  }

  public mutating func removeAll() {
    items = []
    try? FileManager.default.removeItem(at: file)
  }

  private func save() {
    guard let data = try? JSONEncoder().encode(items) else { return }
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
