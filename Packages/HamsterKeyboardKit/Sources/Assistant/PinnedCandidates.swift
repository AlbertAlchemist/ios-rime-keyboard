import Foundation
import HamsterKit
import RimeKit

/// 手动拖动过的候选词，固定在拖到的位置。
///
/// 每串编码各记各的：在「w」里把「我」拖到第一个，以后打 w 第一个都是「我」。没拖过的词照旧按词频排。
struct PinnedCandidates {
  /// 测试时换成临时的
  static var defaults = UserDefaults.hamster
  private static let name = "pinnedCandidates"

  /// 词 → 从 0 开始的位置
  typealias Places = [String: Int]

  static subscript(key: String) -> Places {
    get { (defaults.dictionary(forKey: name)?[key] as? Places) ?? [:] }
    set {
      var all = defaults.dictionary(forKey: name) ?? [:]
      all[key] = newValue.isEmpty ? nil : newValue
      defaults.set(all, forKey: name)
    }
  }

  /// 把固定的词放到位，其他的依次补上
  static func arrange<T>(_ list: [T], places: Places, text: (T) -> String) -> [T] {
    guard !places.isEmpty else { return list }
    var rest = list, fixed: [(place: Int, item: T)] = []
    for (word, place) in places.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
      guard let index = rest.firstIndex(where: { text($0) == word }) else { continue }
      fixed.append((place, rest.remove(at: index)))
    }
    fixed.forEach { rest.insert($0.item, at: min($0.place, rest.count)) }
    return rest
  }

  /// 拖完以后：这个词记下新位置，之前固定的词跟着挪
  static func places(_ old: Places, moving word: String, in order: [String]) -> Places {
    var result = old
    result[word] = 0
    for word in result.keys {
      if let place = order.firstIndex(of: word) { result[word] = place }
    }
    return result
  }
}

/// 联想和英文的习惯文件。新脚本收到通知会自己删；手机上还是旧脚本时，从文件里删，收起键盘后生效
enum HabitFile {
  static func forget(_ word: String, after last: String?, in folder: URL) {
    if let last = last, !last.isEmpty {
      remove(from: folder.appendingPathComponent("habit.txt")) { row in
        guard row.count == 4, row[2] == word else { return false }
        return row[1].hasPrefix("en:") ? last.lowercased().hasSuffix(row[1].dropFirst(3)) : row[1].hasSuffix(last) || last.hasSuffix(row[1])
      }
    } else if word.unicodeScalars.allSatisfy(\.isASCII) {
      let plain = { (text: String) in text.lowercased().replacingOccurrences(of: "'", with: "") }
      remove(from: folder.appendingPathComponent("en_habit.txt")) { $0.count == 3 && plain($0[1]) == plain(word) }
    }
  }

  private static func remove(from file: URL, where matches: ([String]) -> Bool) {
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
    let lines = text.components(separatedBy: "\n")
    let kept = lines.filter { !matches($0.components(separatedBy: "\t")) }
    guard kept.count < lines.count else { return }
    try? kept.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
  }
}

extension CandidateSuggestion {
  /// 邻键纠错补进来的，拼音和打的不同，不能固定
  /// Apple 智能补进来的写法也一样，引擎里没有
  var isCorrection: Bool { additionalInfo[RimeContext.correctedInputKey] != nil || index < 0 }
}

extension RimeContext {
  /// 固定顺序记在哪串编码下
  @MainActor
  var pinKey: String? {
    let mode = asciiMode ? "en:" : ""
    let input = Rime.shared.getInputKeys()
    guard !input.isEmpty else {
      let word = lastCommitted.trimmingCharacters(in: .whitespaces)
      return word.isEmpty || word.count > 8 ? nil : "\(mode)→\(word)"
    }
    // 已经选定前几个字时，只看剩下的编码
    let preedit = rimeContext?.composition?.preedit ?? ""
    guard let last = preedit.lastIndex(where: { $0.unicodeScalars.allSatisfy(\.properties.isIdeographic) }) else { return mode + input }
    let rest = preedit[preedit.index(after: last)...].filter { !$0.isWhitespace }.count
    return rest == 0 ? nil : mode + input.suffix(rest)
  }

  /// 按固定的位置排好，并让排在第一个的显示成首选
  @MainActor
  func pinned(_ candidates: [CandidateSuggestion]) -> [CandidateSuggestion] {
    guard !useContextPaging, !candidates.isEmpty, let key = pinKey else { return candidates }
    let places = PinnedCandidates[key], written = acceptsPinyin ? WrittenWords[key] : []
    guard !places.isEmpty || !written.isEmpty else { return candidates }
    var all = candidates
    let missing = Set(places.keys).union(written).subtracting(all.map(\.text))
    if !missing.isEmpty, all.count >= maximumNumberOfCandidateWords {
      // 固定的词原本排在很后面
      let more = Rime.shared.candidateListWithIndex(index: all.count, andCount: 500)
      for (index, item) in more.enumerated() where missing.contains(item.text) {
        all.append(CandidateSuggestion(index: candidates.count + index, label: "", text: item.text, subtitle: item.comment))
      }
    }
    // 用方向键选到别处时，底色留在那里
    return Self.renumbered(PinnedCandidates.arrange(WrittenWords.place(all, written, for: key, text: \.text), places: places, text: \.text), highlightsFirst: candidates[0].isAutocomplete)
  }

  /// 重排以后，序号和首选的底色跟着位置走
  static func renumbered(_ list: [CandidateSuggestion], highlightsFirst: Bool) -> [CandidateSuggestion] {
    var place = 0
    return list.enumerated().map { position, item in
      var new = item
      if !item.isCorrection {
        place += 1
        new.label = "\(place)"
      }
      if highlightsFirst { new.isAutocomplete = position == 0 }
      if new.isAutocomplete != item.isAutocomplete || new.label != item.label { new.id = UUID() }
      return new
    }
  }

  /// 空格、数字、标点本来由引擎选它自己的首选，顺序改过时换成看到的那个。不归这里管时返回 nil
  @MainActor
  func selectPinned(for text: String) -> Bool? {
    guard !useContextPaging, !userInputKey.isEmpty, text.count == 1, let first = suggestions.first else { return nil }
    applyEnglishCorrection(for: text)
    if text == " " || (acceptsPinyin && ",.?!:，。？！：、；".contains(text)) {
      guard first.isAutocomplete, first.index != 0 || first.isCorrection else { return nil }
      selectSuggestion(at: 0)
      // 标点接着交给引擎
      return text == " " ? true : nil
    }
    guard acceptsPinyin, let number = Int(text), number > 0 else { return nil }
    let list = suggestions.enumerated().filter { !$0.element.isCorrection }
    let size = Int(rimeContext?.menu?.pageSize ?? 0)
    guard number <= min(size, list.count), list[number - 1].element.index != number - 1 else { return nil }
    selectSuggestion(at: list[number - 1].offset)
    return true
  }

  /// 拖完了，记住这个词的位置
  @MainActor
  func pin(_ moved: CandidateSuggestion, in list: [CandidateSuggestion]) {
    guard let key = pinKey else { return }
    calibrator.cancel()
    let order = list.filter { !$0.isCorrection }.map(\.text)
    PinnedCandidates[key] = PinnedCandidates.places(PinnedCandidates[key], moving: moved.text, in: order)
  }

  /// 忘掉一个词：手动固定的位置、学来的词频、联想的习惯都清掉。返回重新排好的候选
  @MainActor
  func forget(_ suggestion: CandidateSuggestion, in list: [CandidateSuggestion]) -> [CandidateSuggestion] {
    if let key = pinKey { PinnedCandidates[key][suggestion.text] = nil }
    AppleCalibrator.forget(suggestion.text, for: Rime.shared.getInputKeys())
    if let key = pinKey { WrittenWords.forget(suggestion.text, for: key) }
    let predicting = isPredicting
    Rime.shared.setProperty("forget_word", value: suggestion.text)
    Rime.shared.setProperty("forget_word", value: "")
    HabitFile.forget(
      suggestion.text.trimmingCharacters(in: .whitespaces),
      after: predicting ? lastCommitted.trimmingCharacters(in: .whitespaces) : nil,
      in: FileManager.appGroupUserDataDirectoryURL.appendingPathComponent("lua"))
    guard !predicting else {
      // 这一次的联想词已经排好，先挪到最后
      return Self.renumbered(list.filter { $0.id != suggestion.id } + [suggestion], highlightsFirst: list.first?.isAutocomplete ?? false)
    }
    Rime.shared.deleteCandidate(index: suggestion.index)
    return currentCandidates()
  }
}
