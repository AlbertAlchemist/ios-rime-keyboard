//
//  KeyCorrection.swift
//
//  按键纠错，分两层：
//  1. 手指落在两个键的交界处时，按正在打的拼音判断想按哪个；按在键中间的永远不动。
//  2. 仍然打出不成拼音的内容时，把落点偏向的那个旁边的键换进去再查一次，结果排在首选后面。
//

import CoreGraphics
import Foundation
import HamsterKit

/// 一次按键：认定的字母，以及落点附近也说得过去的字母
struct KeyTouch: Equatable {
  struct Alternate: Equatable {
    var letter: Character
    /// 越小说明手指离它越近
    var cost: Double
  }

  var letter: Character
  var alternates: [Alternate] = []
}

enum KeyCorrection {
  struct Key {
    var letter: Character
    var frame: CGRect
  }

  /// 手指落点的散布，以键宽、键高为单位
  private static let spread = 0.35
  /// 键中间这一块（离中心的距离）内一定算按准了
  private static let core = CGSize(width: 0.3, height: 0.35)
  /// 旁边的字母至少要比原来的可能这么多倍，才会改
  private static let advantage = 3.0
  /// 预测不到的字母也留一点可能，照顾英文和少见的打法
  private static let floor = 0.002

  private static func offset(_ point: CGPoint, from frame: CGRect) -> CGSize {
    CGSize(width: abs(point.x - frame.midX) / frame.width, height: abs(point.y - frame.midY) / frame.height)
  }

  private static func distance(_ offset: CGSize) -> Double {
    (offset.width * offset.width + offset.height * offset.height) / (2 * spread * spread)
  }

  /// 判断这次按的是哪个字母。typed 是已经打了的拼音，nil 表示不按拼音调整
  static func resolve(_ point: CGPoint, nearest: Key, keys: [Key], typed: String?) -> KeyTouch {
    let offset = offset(point, from: nearest.frame)
    guard offset.width > core.width || offset.height > core.height else { return KeyTouch(letter: nearest.letter) }
    let own = distance(offset)
    var nearby = keys.compactMap { key -> KeyTouch.Alternate? in
      guard key.letter != nearest.letter else { return nil }
      let offset = Self.offset(point, from: key.frame)
      guard offset.width <= 0.75, offset.height <= 0.75 else { return nil }
      return .init(letter: key.letter, cost: max(0, distance(offset) - own))
    }
    var letter = nearest.letter
    if let typed = typed, !nearby.isEmpty {
      let next = PinyinModel.next(after: typed)
      if !next.isEmpty {
        let chance = { (letter: Character) in max(next[letter] ?? 0, floor) }
        let best = nearby.map { ($0, log(chance($0.letter) / chance(nearest.letter)) - $0.cost) }.max { $0.1 < $1.1 }
        if let (key, gain) = best, gain > 0, chance(key.letter) >= chance(nearest.letter) * advantage {
          letter = key.letter
          nearby.removeAll { $0.letter == letter }
          nearby.append(.init(letter: nearest.letter, cost: 0))
        }
      }
    }
    return KeyTouch(letter: letter, alternates: nearby.sorted { $0.cost < $1.cost })
  }

  /// 只管全拼；双拼、五笔、九宫格等的编码规律不同
  static func supports(schema id: String) -> Bool {
    let others = ["double", "flypy", "mspy", "sogou", "ziguang", "abc", "zrm", "xh", "moqi", "t9", "wubi", "cangjie", "stroke", "bopomofo", "jyut", "english", "melt"]
    return !id.isEmpty && !others.contains { id.lowercased().contains($0) }
  }
}

/// 记住这串拼音的每个字母是怎么按出来的，需要时给出换键后的拼音
struct TypoTracker {
  private var pending: [Character: KeyTouch] = [:]
  private(set) var touches: [KeyTouch] = []

  /// 手指按下时记一笔，等字母真的进了输入法再归位
  mutating func note(_ touch: KeyTouch) { pending[touch.letter] = touch }

  /// 和输入法里实际的编码对齐
  mutating func align(with input: String) {
    let letters = Array(input)
    var kept = 0
    while kept < min(letters.count, touches.count), touches[kept].letter == letters[kept] { kept += 1 }
    touches.removeSubrange(kept...)
    for (index, letter) in letters.enumerated().dropFirst(kept) {
      // 只有刚打的最后一个字母对得上刚才那次按键
      touches.append(index == letters.count - 1 ? pending[letter] ?? KeyTouch(letter: letter) : KeyTouch(letter: letter))
    }
    if input.isEmpty || kept < letters.count { pending = [:] }
  }

  /// 现在这串不成拼音时，换一两个按偏了的键能得到的最通顺的拼音
  func corrected() -> String? {
    let letters = touches.map(\.letter)
    guard letters.count >= 2, letters.count <= 40, PinyinModel.score(String(letters)) == 0 else { return nil }
    // 按得最偏的几下最可疑
    let swaps = touches.enumerated()
      .flatMap { index, touch in touch.alternates.map { (index: index, letter: $0.letter, cost: $0.cost) } }
      .sorted { $0.cost < $1.cost }
      .prefix(12)
    guard !swaps.isEmpty else { return nil }
    var best: (String, Double)?
    func attempt(_ changes: [(index: Int, letter: Character, cost: Double)]) {
      var changed = letters
      for change in changes { changed[change.index] = change.letter }
      let text = String(changed)
      let score = PinyinModel.score(text)
      guard score > 0 else { return }
      let value = log(score) - changes.reduce(0) { $0 + $1.cost }
      if value > best?.1 ?? -.infinity { best = (text, value) }
    }
    swaps.forEach { attempt([$0]) }
    if best == nil {
      for (index, first) in swaps.enumerated() {
        for second in swaps.dropFirst(index + 1) where second.index != first.index { attempt([first, second]) }
      }
    }
    return best?.0
  }
}
