//
//  EnglishCorrection.swift
//
//  英文打错时，按空格自动改对。看三样：手指落在哪、词有多常用、接在上一个词后面顺不顺。
//  词和搭配用英文候选的那两份数据（lua/en_words.txt、en_bigrams.txt）。
//

import Foundation
import RimeKit

/// 按第一列排好的大文本，映射进来二分查找，不建表
private final class SortedLines {
  private let data: Data

  init?(_ url: URL) {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return nil }
    self.data = data
  }

  /// 第一列正好是 key 的每一行剩下的内容
  func rows(_ key: String) -> [String] {
    let key = Array(key.utf8) + [9]
    return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [String] in
      func start(of place: Int) -> Int {
        var place = place
        while place > 0, bytes[place - 1] != 10 { place -= 1 }
        return place
      }
      func end(of place: Int) -> Int {
        var place = place
        while place < bytes.count, bytes[place] != 10 { place += 1 }
        return place
      }
      /// 这一行的第一列比 key 小
      func isBefore(_ line: Int) -> Bool {
        for (index, letter) in key.enumerated() {
          guard line + index < bytes.count else { return true }
          let other = bytes[line + index]
          if other != letter { return other < letter }
        }
        return false
      }
      var low = 0, high = bytes.count
      while low < high {
        let line = start(of: (low + high) / 2)
        if isBefore(line) { low = min(end(of: line) + 1, bytes.count) } else { high = line }
      }
      var result: [String] = []
      while low + key.count <= bytes.count, zip(bytes[low ..< low + key.count], key).allSatisfy(==) {
        let end = end(of: low)
        result.append(String(decoding: bytes[low + key.count ..< end], as: UTF8.self).trimmingCharacters(in: .whitespaces))
        low = min(end + 1, bytes.count)
      }
      return result
    }
  }
}

final class EnglishCorrection {
  private let folder: URL
  private let words: SortedLines
  private let pairs: SortedLines?
  private let trie: WordTrie

  init?(folder: URL) {
    guard let words = SortedLines(folder.appendingPathComponent("en_words.txt")), let trie = WordTrie.english else { return nil }
    self.folder = folder
    self.words = words
    self.trie = trie
    pairs = SortedLines(folder.appendingPathComponent("en_bigrams.txt"))
  }

  private static var current: EnglishCorrection?
  /// 输入法正在用的那份数据
  static var shared: EnglishCorrection? {
    guard let user = Rime.shared.userDataFolder else { return nil }
    let folder = user.appendingPathComponent("lua", isDirectory: true)
    if current?.folder != folder { current = EnglishCorrection(folder: folder) }
    return current
  }

  /// 词表里也有、其实是拼错的
  private static let misspelled = [
    "goverment": "government", "untill": "until", "occured": "occurred", "seperate": "separate", "definately": "definitely",
    "comming": "coming", "realy": "really", "belive": "believe", "happend": "happened", "tommorow": "tomorrow",
    "tommorrow": "tomorrow", "tomorow": "tomorrow", "wich": "which", "becuase": "because", "beacuse": "because", "recieve": "receive",
    "recieved": "received", "accomodate": "accommodate", "begining": "beginning", "enviroment": "environment", "neccessary": "necessary",
    "necesary": "necessary", "occurence": "occurrence", "succesful": "successful", "successfull": "successful", "truely": "truly",
    "wierd": "weird", "writting": "writing", "arguement": "argument", "calender": "calendar", "existance": "existence",
    "independant": "independent", "publically": "publicly", "refered": "referred", "tounge": "tongue", "basicly": "basically",
    "finaly": "finally", "probaly": "probably", "probly": "probably", "usefull": "useful", "wether": "whether", "whith": "with",
  ]

  /// 词表里没有的词（人名、缩写）当作这么常用
  private static let unknown = log(3e-9)
  private static let margin = 1.5

  private struct Word { var text: String; var chance: Double }

  /// 键相同的几种写法，如 im → I'm
  private func spellings(_ key: String) -> [Word] {
    words.rows(key).compactMap { row in
      let parts = row.split(separator: "\t")
      guard parts.count == 2, let score = Double(parts[1]) else { return nil }
      return Word(text: String(parts[0]), chance: pow(10, score / 1000))
    }
  }

  private static let expanded = ["n't": "not", "'m": "am", "'s": "is", "'re": "are", "'ll": "will", "'ve": "have", "'d": "would"]
  private var followed: (word: String, next: [String: Double]) = ("", [:])

  private func followers(of word: String?) -> [String: Double] {
    guard var word = word?.lowercased(), !word.isEmpty else { return [:] }
    if let short = Self.expanded.first(where: { word.hasSuffix($0.key) }) { word = short.value }
    guard followed.word != word else { return followed.next }
    var next: [String: Double] = [:]
    let row = pairs?.rows(word).first?.split(separator: " ") ?? []
    for index in stride(from: 0, to: row.count - 1, by: 2) {
      if let score = Double(row[index + 1]) { next[String(row[index])] = pow(10, score / 1000) }
    }
    followed = (word, next)
    return next
  }

  /// 光标前面的情况
  struct Context: Equatable {
    /// 紧挨着的上一个词
    var previous: String?
    var startsSentence = false

    /// 接在网址、邮箱、代码中间时是 nil，不改
    init?(_ text: String) {
      guard let last = text.last else { startsSentence = true; return }
      if last.isNewline { startsSentence = true; return }
      guard last.isWhitespace else {
        // 前面贴着汉字、引号、括号也算新开头
        guard !last.isASCII || "\"'([".contains(last) else { return nil }
        startsSentence = true
        return
      }
      let words = text.trimmingCharacters(in: .whitespaces)
      startsSentence = words.last.map { ".!?".contains($0) || !$0.isASCII } ?? true
      previous = words.range(of: "[A-Za-z']+$", options: .regularExpression).map { String(words[$0]) }
    }
  }

  /// 打的是 typed，应该改成什么。不用改时是 nil
  func correction(of typed: String, touches: [KeyTouch], in context: Context) -> String? {
    guard typed.count <= 24, typed.utf8.allSatisfy({ ($0 | 32) >= 97 && ($0 | 32) <= 122 }), touches.count == typed.count else { return nil }
    // iPhone、USA 这样大写的是特意打的
    guard !typed.dropFirst().contains(where: \.isUppercase) else { return nil }
    let isCapital = typed.first?.isUppercase == true, key = typed.lowercased()
    guard let word = best(for: key, touches: touches, context: context, keepsLetters: isCapital && !context.startsSentence) else { return nil }
    // iPhone 这样的写法照词表的
    let result = isCapital && !word.contains(where: \.isUppercase) ? word.prefix(1).uppercased() + word.dropFirst() : word
    return result == typed ? nil : result
  }

  private func best(for key: String, touches: [KeyTouch], context: Context, keepsLetters: Bool) -> String? {
    if !keepsLetters, let right = Self.misspelled[key] { return right }
    let letters = Array(key.utf8), known = spellings(key), next = followers(of: context.previous)
    func value(_ word: Word) -> Double { log(0.3 * word.chance + 0.7 * (next[word.text] ?? next[word.text.lowercased()] ?? 0) + 1e-12) }
    let spelling = known.map { ($0, value($0)) }.max { $0.1 < $1.1 }

    if !keepsLetters {
      let isCentered = touches.allSatisfy(\.isCentered)
      let plain = -zip(touches, letters).reduce(0) { $0 + $1.0.cost(of: $1.1) }
      var costs: [String: Double] = [:]
      if !isCentered {
        for guess in trie.guesses(touches, joins: false) {
          costs[guess.text] = -zip(touches, guess.text.utf8).reduce(0) { $0 + $1.0.cost(of: $1.1) }
        }
      }
      // 按得很正的词表里的词不动；太短的只看落点
      if known.isEmpty || (!isCentered && letters.count >= 4) {
        for (edit, cost) in Self.edits(letters) {
          // 按得很正又不认识的，只管打反的，和长一点的词里多打、少打的
          guard !isCentered || letters.count >= (edit.count == letters.count ? 3 : 5), trie.contains(edit) else { continue }
          let text = String(decoding: edit, as: UTF8.self)
          costs[text] = max(costs[text] ?? -.infinity, cost)
        }
      }
      costs[key] = nil
      var top: (text: String, score: Double)?
      for (other, cost) in costs {
        for word in spellings(other) {
          let score = cost + value(word)
          if score > top?.score ?? -.infinity { top = (word.text, score) }
        }
      }
      if let top = top, top.score > plain + (spelling?.1 ?? Self.unknown) + Self.margin, !isHabit(key) { return top.text }
    }
    // 字母没错，写法不对：i → I，dont → don't
    guard let right = spelling?.0, !known.contains(where: { $0.text == key }), right.chance > 1e-6,
          // lol 这样的缩写，小写也是对的
          right.text.count == 1 || right.text != right.text.uppercased() else { return nil }
    return right.text
  }

  /// 打反、多打、少打一个字母
  private static func edits(_ letters: [UInt8]) -> [([UInt8], Double)] {
    guard letters.count >= 2 else { return [] }
    var result: [([UInt8], Double)] = []
    for index in letters.indices {
      if index + 1 < letters.count, letters[index] != letters[index + 1] {
        var other = letters
        other.swapAt(index, index + 1)
        result.append((other, -4.5))
      }
      var other = letters
      other.remove(at: index)
      result.append((other, -5.5))
    }
    for index in 0 ... letters.count {
      for letter in UInt8(ascii: "a") ... UInt8(ascii: "z") {
        var other = letters
        other.insert(letter, at: index)
        result.append((other, -5.5))
      }
    }
    return result
  }

  // MARK: 自己常用的词

  private var habits: (date: Date, counts: [String: Double])?

  /// 自己打过两次的词，词表里没有也不改
  private func isHabit(_ key: String) -> Bool {
    let file = folder.appendingPathComponent("en_habit.txt")
    guard let date = (try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path))?[.modificationDate] as? Date else { return false }
    if habits?.date != date {
      var counts: [String: Double] = [:]
      for line in (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n") ?? [] {
        let row = line.split(separator: "\t")
        guard row.count == 3, let count = Double(row[2].trimmingCharacters(in: .whitespaces)) else { continue }
        counts[row[1].lowercased().replacingOccurrences(of: "'", with: ""), default: 0] += count
      }
      habits = (date, counts)
    }
    return habits?.counts[key] ?? 0 >= 1.5
  }
}
