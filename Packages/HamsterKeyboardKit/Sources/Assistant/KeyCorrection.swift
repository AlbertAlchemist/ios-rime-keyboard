//
//  KeyCorrection.swift
//
//  旁键纠错：记住每一下按在哪里，打完一串以后，把落点和词表放在一起看，找出最可能想打的那一串。
//  只看一个字母猜不准，按在交界处也不当场改判；整串一起看才知道是哪一下按偏了。
//

import CoreGraphics
import Foundation
import HamsterKit

/// 一次按键：按到的字母，以及附近每个键的代价
struct KeyTouch: Equatable {
  struct Reach: Equatable {
    var letter: UInt8
    /// 离手指最近的键是 0，越远越大
    var cost: Double
  }

  /// 按到的字母，一律小写
  var letter: UInt8
  var reach: [Reach]
  /// 按在键中间。整串都按得很正，就当是故意的
  var isCentered = true

  /// 不知道按在哪里，就当按得很正
  init(letter: UInt8) {
    self.letter = letter
    reach = [.init(letter: letter, cost: 0)]
  }

  init(letter: UInt8, reach: [Reach], isCentered: Bool) {
    self.letter = letter
    self.reach = reach
    self.isCentered = isCentered
  }

  func cost(of letter: UInt8) -> Double { reach.first { $0.letter == letter }?.cost ?? 12 }
}

enum KeyCorrection {
  struct Key {
    var letter: UInt8
    var frame: CGRect
  }

  /// 手指落点的散布，以键宽、键高为单位
  private static let spread = 0.33

  static func touch(_ point: CGPoint, on pressed: Key, keys: [Key]) -> KeyTouch {
    func distance(_ frame: CGRect) -> Double {
      let x = (point.x - frame.midX) / frame.width, y = (point.y - frame.midY) / frame.height
      return abs(x) < 1.3 && abs(y) < 1.3 ? (x * x + y * y) / (2 * spread * spread) : .infinity
    }
    let all = keys.map { (letter: $0.letter, distance: distance($0.frame)) }
    let nearest = all.map(\.distance).min() ?? 0
    var reach = all.filter { $0.distance - nearest <= 9 }.map { KeyTouch.Reach(letter: $0.letter, cost: $0.distance - nearest) }
    let own = distance(pressed.frame)
    if !reach.contains(where: { $0.letter == pressed.letter }) { reach.append(.init(letter: pressed.letter, cost: 9)) }
    return KeyTouch(letter: pressed.letter, reach: reach, isCentered: own < 1)
  }

  /// 换键后的拼音
  struct Fix: Equatable {
    var text: String
    /// 有把握就排第一，直接上屏；没把握只排在第二个
    var isSure: Bool
  }

  /// 至少要比原样说得通这么多才算有把握
  private static let margin = 4.0

  /// 全拼：换一两个按偏了的键，是不是更说得通
  static func pinyin(_ touches: [KeyTouch], in words: WordTrie? = .pinyin) -> Fix? {
    let letters = touches.map(\.letter)
    guard let words = words, (2 ... 40).contains(letters.count), touches.contains(where: { !$0.isCentered }),
          // 全是声母的是简拼
          letters.contains(where: WordTrie.vowels.contains),
          let best = words.guesses(touches, joins: true).first, best.text != String(decoding: letters, as: UTF8.self)
    else { return nil }
    guard let plain = words.plain(letters) else { return Fix(text: best.text, isSure: true) }
    let gain = best.score - plain + touches.reduce(0) { $0 + $1.cost(of: $1.letter) }
    return gain > 0 ? Fix(text: best.text, isSure: gain > margin) : nil
  }

  /// 只管全拼；双拼、五笔、九宫格等的编码规律不同
  static func supports(schema id: String) -> Bool {
    let others = ["double", "flypy", "mspy", "sogou", "ziguang", "abc", "zrm", "xh", "moqi", "t9", "wubi", "cangjie", "stroke", "bopomofo", "jyut", "english", "melt"]
    return !id.isEmpty && !others.contains { id.lowercased().contains($0) }
  }
}

/// 记住正在打的这串，每个字母是怎么按出来的
struct TypoTracker {
  private var pending: [UInt8: KeyTouch] = [:]
  private(set) var touches: [KeyTouch] = []

  /// 手指按下时记一笔，等字母真的进了输入法再归位
  mutating func note(_ touch: KeyTouch) { pending[touch.letter] = touch }

  /// 和输入法里实际的编码对齐
  mutating func align(with input: String) {
    let letters = Array(input.lowercased().utf8)
    var kept = 0
    while kept < min(letters.count, touches.count), touches[kept].letter == letters[kept] { kept += 1 }
    touches.removeSubrange(kept...)
    for (index, letter) in letters.enumerated().dropFirst(kept) {
      // 只有刚打的最后一个字母对得上刚才那次按键
      touches.append(index == letters.count - 1 ? pending[letter] ?? KeyTouch(letter: letter) : KeyTouch(letter: letter))
    }
    if input.isEmpty || kept < letters.count { pending = [:] }
  }
}
