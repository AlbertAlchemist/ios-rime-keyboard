//
//  WordTrie.swift
//
//  按键纠错用的词表：一棵字母树，每个词带着常用程度。文件由 scripts/key-tables.py 做好，用的时候映射进来，不占键盘的内存。
//

import Foundation

final class WordTrie {
  /// 拼音：白霜词库里最常用的六万个
  static let pinyin = WordTrie(named: "pinyin")
  static let english = WordTrie(named: "english")

  private let data: NSData
  private let bytes: UnsafePointer<UInt8>

  init?(named name: String) {
    guard let url = Bundle.module.url(forResource: name, withExtension: "trie"),
          let data = try? NSData(contentsOf: url, options: .mappedIfSafe), data.length >= 8 else { return nil }
    self.data = data
    bytes = data.bytes.assumingMemoryBound(to: UInt8.self)
  }

  private func score(_ value: UInt8) -> Double { (1 - Double(value)) / 10 }

  /// 正好是一个词时，概率的对数
  func word(_ node: Int) -> Double? {
    let value = bytes[node * 8 + 5]
    return value == 0 ? nil : score(value)
  }

  /// 从这里往下最常用的词
  func best(_ node: Int) -> Double { score(bytes[node * 8 + 6]) }

  func child(_ node: Int, _ letter: UInt8) -> Int? {
    let place = node * 8
    let first = Int(bytes[place]) | Int(bytes[place + 1]) << 8 | Int(bytes[place + 2]) << 16
    // 孩子按字母排好了
    var low = first, high = first + Int(bytes[place + 3])
    while low < high {
      let middle = (low + high) / 2, found = bytes[middle * 8 + 4]
      if found == letter { return middle }
      if found < letter { low = middle + 1 } else { high = middle }
    }
    return nil
  }

  func contains(_ word: some Sequence<UInt8>) -> Bool {
    var node = 0
    for letter in word {
      guard let next = child(node, letter) else { return false }
      node = next
    }
    return self.word(node) != nil
  }

  // MARK: 按落点找最可能的一串

  struct Guess: Equatable {
    var text: String
    /// 词的常用程度减去落点的代价，都是对数
    var score: Double
  }

  /// 最后一个词没打完时的折扣
  private static let unfinished = -1.5

  private struct Path {
    var node: Int
    var text: UInt64
    var score: Double
    var trail: Int32
  }

  private struct Place: Hashable { var node: Int; var text: UInt64 }

  /// 每一步留下的几条路。接着打字时只算新按的那一下
  private var steps: [(touch: KeyTouch, joins: Bool, paths: [Path])] = []
  private var trail: [(parent: Int32, letter: UInt8)] = []

  /// 每一下都可能是附近的几个键，和词表一起看，找出最说得通的几串，最好的在前面。
  /// joins 是连着打好几个词（拼音），否则只认一个完整的词（英文）
  func guesses(_ touches: [KeyTouch], joins: Bool, width: Int = 60) -> [Guess] {
    var kept = 0
    while kept < min(touches.count, steps.count), steps[kept].touch == touches[kept], steps[kept].joins == joins { kept += 1 }
    steps.removeSubrange(kept...)
    if kept == 0 { trail = [] }
    for touch in touches.dropFirst(kept) {
      let paths = steps.last?.paths ?? [Path(node: 0, text: 0, score: 0, trail: -1)]
      var next: [Place: Path] = [:]
      for path in paths {
        let restart = joins && path.node != 0 ? word(path.node).map { path.score + $0 } : nil
        for reach in touch.reach {
          let text = path.text &* 31 &+ UInt64(reach.letter)
          for (from, score) in [(path.node, path.score), (0, restart ?? -.infinity)] where score > -.infinity {
            guard let node = child(from, reach.letter) else { continue }
            let place = Place(node: node, text: text), score = score - reach.cost
            if score > next[place]?.score ?? -.infinity {
              trail.append((path.trail, reach.letter))
              next[place] = Path(node: node, text: text, score: score, trail: Int32(trail.count - 1))
            }
          }
        }
      }
      let ranked = next.values.map { ($0, $0.score + best($0.node)) }.sorted { ($0.1, $0.0.text) > ($1.1, $1.0.text) }.prefix(width).map(\.0)
      steps.append((touch, joins, ranked))
    }
    guard let paths = steps.last?.paths, !paths.isEmpty else { return [] }
    var results: [UInt64: (score: Double, trail: Int32)] = [:]
    for path in paths {
      let whole = word(path.node), part = joins ? best(path.node) + Self.unfinished : nil
      guard let end = [whole, part].compactMap({ $0 }).max() else { continue }
      if path.score + end > results[path.text]?.score ?? -.infinity { results[path.text] = (path.score + end, path.trail) }
    }
    return results.values.sorted { $0.score > $1.score }.map { result in
      var letters: [UInt8] = [], place = result.trail
      while place >= 0 { letters.append(trail[Int(place)].letter); place = trail[Int(place)].parent }
      return Guess(text: String(decoding: letters.reversed(), as: UTF8.self), score: result.score)
    }
  }

  /// 照原样看，这串拼音有多通顺。只打声母（简拼）也算，代价高一些；怎么都切不开时是 nil
  func plain(_ letters: [UInt8], initial: Double = -5) -> Double? {
    var scores = [Double](repeating: -.infinity, count: letters.count + 1)
    scores[0] = 0
    for start in letters.indices where scores[start] > -.infinity {
      var node = 0
      for end in start ..< letters.count {
        guard let next = child(node, letters[end]) else { break }
        node = next
        if let word = word(node) { scores[end + 1] = max(scores[end + 1], scores[start] + word) }
        if end == letters.count - 1 { scores[end + 1] = max(scores[end + 1], scores[start] + best(node) + Self.unfinished) }
      }
      guard !Self.vowels.contains(letters[start]) else { continue }
      scores[start + 1] = max(scores[start + 1], scores[start] + initial)
      if "zcs".utf8.contains(letters[start]), start + 1 < letters.count, letters[start + 1] == UInt8(ascii: "h") {
        scores[start + 2] = max(scores[start + 2], scores[start] + initial)
      }
    }
    return scores[letters.count] > -.infinity ? scores[letters.count] : nil
  }

  static let vowels = Set("aeiouv".utf8)
}
