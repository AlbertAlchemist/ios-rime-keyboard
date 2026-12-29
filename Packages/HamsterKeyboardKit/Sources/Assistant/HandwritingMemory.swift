import Foundation
import HamsterKit
import RimeKit

/// 手写上屏的字也记进词频。
///
/// 不直接改词库：用这个字的拼音在引擎里打一遍、选中它，词频由输入方案照平时的规则累计。
enum HandwrittenWord {
  /// 文字里连着的汉字，太长的不像一个词，不记
  static func words(in text: String) -> [String] {
    text.split { !$0.unicodeScalars.allSatisfy(\.properties.isIdeographic) }.map(String.init).filter { $0.count <= 8 }
  }

  /// 打出这个词要按的键，ü 写成 v
  static func keys(for word: String) -> String? {
    if word.count == 1, let main = Readings.of(word).first { return plain(main) }
    guard let syllables = syllables(of: word) else { return nil }
    // 「西安」不加隔开的符号会变成 xian
    return syllables.reduce("") { $0 + (!$0.isEmpty && "aoe".contains($1.first!) ? "'" : "") + $1 }
  }

  /// 每个字的读音。先分词再注音，「银行」才不会读成 yin xing
  private static func syllables(of word: String) -> [String]? {
    let text = word as NSString, range = CFRange(location: 0, length: text.length)
    guard let tokenizer = CFStringTokenizerCreate(nil, text, range, kCFStringTokenizerUnitWordBoundary, Locale(identifier: "zh-Hans") as CFLocale) else { return nil }
    var result: [String] = []
    while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
      let found = CFStringTokenizerGetCurrentTokenRange(tokenizer)
      let token = text.substring(with: NSRange(location: found.location, length: found.length))
      guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String else { return nil }
      // 整个词的读音是连着的，对照每个字单独的读音切开
      let single = token.map { plain(String($0).applyingTransform(.mandarinToLatin, reverse: false) ?? "") }
      guard let parts = split(Substring(plain(latin)), like: single[...])?.parts else { return nil }
      result += parts
    }
    return result.count == word.count ? result : nil
  }

  /// 整个词带声调的读音
  static func latin(of word: String) -> String? {
    let range = CFRange(location: 0, length: (word as NSString).length)
    guard let tokenizer = CFStringTokenizerCreate(nil, word as CFString, range, kCFStringTokenizerUnitWordBoundary, Locale(identifier: "zh-Hans") as CFLocale) else { return nil }
    var result: [String] = []
    while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
      guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String else { return nil }
      result.append(latin)
    }
    return result.isEmpty ? nil : result.joined(separator: " ")
  }

  static func plain(_ latin: String) -> String {
    let letters = ["ü", "ǖ", "ǘ", "ǚ", "ǜ"].reduce(latin.lowercased()) { $0.replacingOccurrences(of: $1, with: "v") }
    return (letters.applyingTransform(.stripDiacritics, reverse: false) ?? "").filter { ("a" ... "z").contains($0) }
  }

  /// 切成和字数一样多的段，和单字读音对得上的越多越好
  private static func split(_ latin: Substring, like single: ArraySlice<String>) -> (parts: [String], score: Int)? {
    guard let first = single.first else { return latin.isEmpty ? ([], 0) : nil }
    return (1 ... 6).compactMap { length -> (parts: [String], score: Int)? in
      let part = String(latin.prefix(length))
      guard part.count == length, part.contains(where: { "aoeiuv".contains($0) }),
            let rest = split(latin.dropFirst(length), like: single.dropFirst()) else { return nil }
      return ([part] + rest.parts, rest.score + (part == first ? 1 : 0))
    }.max { $0.score < $1.score }
  }
}

extension RimeContext {
  /// 手写的字定下来了
  @MainActor
  func wrote(_ text: String) {
    WrittenWords.add(text)
    learnLater(text)
  }

  /// 先记下来，等没在打字时再学，不占用按键的时间
  @MainActor
  func learnLater(_ text: String) {
    unlearned = Array((unlearned + HandwrittenWord.words(in: text)).suffix(50))
    guard !unlearned.isEmpty, learning == nil else { return }
    learning = Task { [weak self] in
      repeat {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        // 正在打拼音、正显示着联想词，都再等等
        if let self = self, self.userInputKey.isEmpty, self.suggestions.isEmpty { self.learnNow() }
      } while self?.unlearned.isEmpty == false
      self?.learning = nil
    }
  }

  /// 把还没学的都学了。刚写完就打字时只学最近几个，不耽误按键
  @MainActor
  func learnNow(_ limit: Int = .max) {
    guard !unlearned.isEmpty, userInputKey.isEmpty, isRunning else { return }
    let words = Array(unlearned.suffix(limit))
    unlearned.removeLast(words.count)
    guard KeyCorrection.supports(schema: currentSchema?.schemaId ?? "") else { return }
    if !suggestions.isEmpty { reset() }
    Rime.shared.exclusively {
      isLearning = true
      let ascii = Rime.shared.isAsciiMode()
      if ascii { Rime.shared.asciiMode(false) }
      words.forEach { _ = learn($0) }
      if ascii { Rime.shared.asciiMode(true) }
      isLearning = false
    }
  }

  /// 词库里有整个词就选整个词，没有就一段一段选，选完引擎会把它记成新词
  @MainActor
  private func learn(_ word: String) -> Bool {
    guard let keys = HandwrittenWord.keys(for: word) else { return false }
    Rime.shared.cleanComposition()
    defer {
      _ = Rime.shared.getCommitText()
      Rime.shared.cleanComposition()
    }
    for key in keys { guard Rime.shared.inputKey(String(key)) else { return false } }
    var rest = word
    while !rest.isEmpty {
      // 候选可能已经转成繁体
      let forms = [rest, rest.traditionalChinese]
      // 常用字都在前面，找不到再往后翻
      let found = [60, 600].lazy.compactMap { count in
        Rime.shared.candidateListWithIndex(index: 0, andCount: count).enumerated()
          .filter { item in !item.element.text.isEmpty && forms.contains { $0.hasPrefix(item.element.text) } }
          .max { ($0.element.text.count, -$0.offset) < ($1.element.text.count, -$1.offset) }
      }.first
      guard let found = found, Rime.shared.selectCandidate(index: found.offset) else { return false }
      rest.removeFirst(found.element.text.count)
    }
    return true
  }
}
