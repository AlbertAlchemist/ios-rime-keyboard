//
//  WholeDocument.swift
//
//  系统不让第三方键盘「选中」文字，也一次只给光标附近的一段。
//  「全选」因此是把光标走一遍，把整个输入框的文字读出来，再整体复制、剪切或删除。
//

import UIKit

@MainActor
struct WholeDocument {
  let proxy: UITextDocumentProxy

  private static let maxSteps = 300
  /// 连续空行之间移动时前后文看不出变化，多试几次才算到头
  private static let maxStalls = 6

  private var before: String { proxy.documentContextBeforeInput ?? "" }
  private var after: String { proxy.documentContextAfterInput ?? "" }

  /// 等 App 把光标的新位置告诉键盘
  private func settle() async {
    try? await Task.sleep(nanoseconds: 50_000_000)
  }

  func moveToEnd() async {
    var stalls = 0
    for _ in 0 ..< Self.maxSteps {
      let old = (before, after)
      proxy.adjustTextPosition(byCharacterOffset: max(old.1.utf16.count, 1))
      await settle()
      stalls = old == (before, after) ? stalls + 1 : 0
      if stalls >= Self.maxStalls { return }
    }
  }

  func moveToStart() async {
    var stalls = 0
    for _ in 0 ..< Self.maxSteps {
      let old = (before, after)
      proxy.adjustTextPosition(byCharacterOffset: -max(old.0.utf16.count, 1))
      await settle()
      stalls = old == (before, after) ? stalls + 1 : 0
      if stalls >= Self.maxStalls { return }
    }
  }

  /// 读出全部文字，光标停在末尾
  func readAll() async -> String {
    await moveToEnd()
    var parts = [String]()
    var stalls = 0
    for _ in 0 ..< Self.maxSteps {
      let old = (before, after)
      proxy.adjustTextPosition(byCharacterOffset: -max(old.0.utf16.count, 1))
      await settle()
      if old == (before, after) {
        stalls += 1
        if stalls >= Self.maxStalls { break }
        continue
      }
      // 刚才没变化的几步是空行
      parts.append(String(repeating: "\n", count: stalls))
      stalls = 0
      // 段首拿不到前文，退一格跨过换行
      parts.append(old.0.isEmpty ? String(after.prefix(1)) : old.0)
    }
    await moveToEnd()
    return parts.reversed().joined()
  }

  /// 删除全部文字
  func deleteAll() async {
    await moveToEnd()
    var emptyRounds = 0
    for _ in 0 ..< Self.maxSteps {
      let old = before
      for _ in 0 ..< max(old.count, 1) { proxy.deleteBackward() }
      await settle()
      emptyRounds = old.isEmpty && before.isEmpty ? emptyRounds + 1 : 0
      if !proxy.hasText || emptyRounds >= Self.maxStalls { return }
    }
  }
}
