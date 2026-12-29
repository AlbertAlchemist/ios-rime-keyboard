import Foundation
import HamsterKit
import RimeKit

/// 每个字的读音，最常用的在前
enum Readings {
  /// 多音字，和系统注音不对的字。读音来自 pypinyin（MIT），先后按白霜词库里的用量排
  private static let table: [Character: [String]] = {
    guard let file = Bundle.hamsterKeyboard.url(forResource: "readings", withExtension: "txt"),
          let text = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
    return text.split(separator: "\n").reduce(into: [:]) { all, line in
      guard let first = line.first else { return }
      all[first] = line.dropFirst().split(separator: " ").map(String.init)
    }
  }()

  static func of(_ character: Character) -> [String] {
    guard character.unicodeScalars.allSatisfy(\.properties.isIdeographic) else { return [] }
    if let found = table[character] { return found }
    let text = String(character)
    guard let latin = text.applyingTransform(.mandarinToLatin, reverse: false), latin != text else { return [] }
    return [latin]
  }

  /// 标在手写候选后面的：一个字列出各个读音，词就标整个词的
  static func of(_ text: String) -> [String] {
    if text.count == 1, let first = text.first { return of(first) }
    return HandwrittenWord.latin(of: text).map { [$0] } ?? []
  }
}

/// 打过哪些字。没打过的字，手写出来才标拼音。只存在手机上
@MainActor
enum TypedCharacters {
  /// 测试时换成临时的
  static var defaults = UserDefaults.hamster { didSet { loaded = nil } }
  static var habits = { FileManager.appGroupUserDataDirectoryURL.appendingPathComponent("lua/habit.txt") }
  private static let name = "typedCharacters"
  private static var loaded: Set<Character>?

  private static var all: Set<Character> {
    if let loaded = loaded { return loaded }
    if let saved = defaults.string(forKey: name) {
      loaded = Set(saved)
      return Set(saved)
    }
    // 第一次：开始记录以前打过的，从联想的习惯里补。单独的生僻字可能是手写的，不算
    let rows = ((try? String(contentsOf: habits(), encoding: .utf8)) ?? "").components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }
    let words = rows.filter { $0.count == 4 }.flatMap { $0[1 ... 2] }.filter { $0.count > 1 || CommonCharacters.all.contains($0) }
    let found = Set(words.joined().filter(isHan))
    loaded = found
    defaults.set(String(found), forKey: name)
    return found
  }

  private static func isHan(_ character: Character) -> Bool { character.unicodeScalars.allSatisfy(\.properties.isIdeographic) }

  static func add(_ text: String) {
    let new = text.filter { isHan($0) && !all.contains($0) }
    guard !new.isEmpty else { return }
    loaded?.formUnion(new)
    defaults.set(String(all), forKey: name)
  }

  /// 这几个字全都打过
  static func contains(_ text: String) -> Bool { text.allSatisfy { !isHan($0) || all.contains($0) } }
}

/// 每个读音下的常用字，按白霜词库里的用量取前 1500
enum CommonCharacters {
  private static let table: [String: Set<String>] = {
    guard let file = Bundle.hamsterKeyboard.url(forResource: "common", withExtension: "txt"),
          let text = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
    return text.split(separator: "\n").reduce(into: [:]) { all, line in
      let input = line.prefix { $0.isASCII }
      all[String(input)] = Set(line.dropFirst(input.count).map(String.init))
    }
  }()

  static func contains(_ character: String, for input: String) -> Bool { table[input]?.contains(character) ?? false }
  static let all = Set(table.values.joined())
}

/// 手写过、还没用拼音打过的字：排在常用字和打过的字后面，一次都没打过的字前面。
/// 用拼音打过一次以后，就只看词频。每串拼音留最近两个
@MainActor
enum WrittenWords {
  /// 测试时换成临时的
  static var defaults = UserDefaults.hamster
  private static let name = "writtenWords"

  static subscript(input: String) -> [String] { (all[input] ?? []).filter { !TypedCharacters.contains($0) } }
  private static var all: [String: [String]] { defaults.dictionary(forKey: name) as? [String: [String]] ?? [:] }

  static func add(_ text: String) {
    var all = all
    for word in HandwrittenWord.words(in: text) where word.count == 1 && !TypedCharacters.contains(word) {
      for input in Set(Readings.of(word).map(HandwrittenWord.plain)) where !input.isEmpty {
        all[input] = Array(([word] + (all[input] ?? []).filter { $0 != word }).prefix(2))
      }
    }
    defaults.set(all, forKey: name)
  }

  static func forget(_ word: String, for input: String) {
    var all = all
    guard let words = all[input], words.contains(word) else { return }
    let rest = words.filter { $0 != word }
    all[input] = rest.isEmpty ? nil : rest
    defaults.set(all, forKey: name)
  }

  static func place<T>(_ list: [T], _ words: [String], for input: String, text: (T) -> String) -> [T] {
    var rest = list
    // 最近写的最后放，排在前面
    for word in words.reversed() {
      guard let index = rest.firstIndex(where: { text($0) == word }) else { continue }
      let item = rest.remove(at: index)
      // 常用字全都在它前面；夹在中间的字没打过的，挪到它后面
      let end = max(index, (rest.lastIndex { CommonCharacters.contains(text($0), for: input) } ?? -1) + 1)
      func isUnused(_ item: T) -> Bool {
        let text = text(item)
        return text.count == 1 && text.unicodeScalars.allSatisfy(\.properties.isIdeographic)
          && !CommonCharacters.contains(text, for: input) && !TypedCharacters.contains(text)
      }
      rest = rest[..<end].filter { !isUnused($0) } + [item] + rest[..<end].filter(isUnused) + rest[end...]
    }
    return rest
  }
}
