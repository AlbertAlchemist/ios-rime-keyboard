//
//  AutoCorrection.swift
//
//  把旁键纠错接进候选栏：有把握的直接作首选，空格、标点上屏的就是它；紧接着按一下删除就还原成原来打的，以后不再改这一串。
//

import Foundation
import HamsterKit
import RimeKit

/// 改过又被还原的、或者明确选了原样的，以后不再改
enum KeptInputs {
  /// 测试时换成临时的
  static var defaults = UserDefaults.hamster
  private static let name = "keptInputs"

  static func contains(_ input: String) -> Bool { defaults.stringArray(forKey: name)?.contains(input) ?? false }

  static func add(_ input: String) {
    guard !contains(input) else { return }
    defaults.set(((defaults.stringArray(forKey: name) ?? []) + [input]).suffix(500).map { $0 }, forKey: name)
  }
}

/// 刚刚自动改过的，按删除可以还原
struct UndoableCorrection {
  /// 原来打的
  var typed: String
  /// 已经写进输入框的
  var inserted: String
}

extension RimeContext {
  static var correctedInputKey: String { "correctedInput" }

  @MainActor private var keptKey: String { (asciiMode ? "en:" : "") + Rime.shared.getInputKeys() }

  /// 空格和标点会直接用上的那个纠错结果
  @MainActor
  private var automatic: CandidateSuggestion? { suggestions.prefix(2).first { $0.isAutocomplete && $0.additionalInfo[Self.correctedInputKey] != nil } }

  /// 打错时，把改好的候选放进来
  @MainActor
  func insertCorrections(into candidates: [CandidateSuggestion]) -> [CandidateSuggestion] {
    guard AssistantSettings.suggestsNeighborKeys, !useContextPaging, asciiMode || acceptsPinyin, !candidates.isEmpty else { return candidates }
    let input = Rime.shared.getInputKeys()
    typos.align(with: input)
    // 已经选定了前半句，或光标不在末尾时不打扰
    guard !input.isEmpty, userInputKey.unicodeScalars.allSatisfy(\.isASCII), Rime.shared.getCaretPosition() == input.utf8.count else { return candidates }
    let key = keptKey
    let isAllowed = AssistantSettings.autoCorrects && candidates[0].isAutocomplete && refused != input
      && PinnedCandidates[key].isEmpty && !KeptInputs.contains(key)
    return asciiMode ? englishCorrection(input, candidates, isAllowed) : pinyinCorrection(input, candidates, isAllowed)
  }

  @MainActor
  private func pinyinCorrection(_ input: String, _ candidates: [CandidateSuggestion], _ isAllowed: Bool) -> [CandidateSuggestion] {
    guard let fix = KeyCorrection.pinyin(typos.touches) else { return candidates }
    // 借用同一个输入法会话查一次，再换回原来的
    guard Rime.shared.replaceInputKeys(fix.text, startPos: 0, count: input.utf8.count) else { return candidates }
    let found = Rime.shared.candidateListWithIndex(index: 0, andCount: 2)
    _ = Rime.shared.replaceInputKeys(input, startPos: 0, count: fix.text.utf8.count)

    let shown = Set(candidates.prefix(3).map(\.text))
    let extra = found.enumerated().filter { !shown.contains($0.element.text) }.map { index, candidate in
      CandidateSuggestion(index: index, label: "", text: candidate.text, subtitle: fix.text, additionalInfo: [Self.correctedInputKey: fix.text])
    }
    // 中文里打的英文单词，词库认得就不抢首选
    let isEnglish = candidates.prefix(5).contains { $0.text.lowercased() == input }
    guard isAllowed, fix.isSure, !isEnglish, let first = extra.first, first.index == 0 else {
      return Array(candidates.prefix(1)) + extra + Array(candidates.dropFirst())
    }
    return Self.renumbered([first, candidates[0]] + extra.dropFirst() + candidates.dropFirst(), highlightsFirst: true)
  }

  /// 英文的第一个永远是原样，改好的放第二个，有把握时底色跟过去
  @MainActor
  private func englishCorrection(_ input: String, _ candidates: [CandidateSuggestion], _ isAllowed: Bool) -> [CandidateSuggestion] {
    guard candidates[0].text == input, allowsEnglishCorrection(),
          let context = EnglishCorrection.Context(AppleJudge.withoutTyping(calibrator.textBefore(), typing: userInputKey)),
          let word = EnglishCorrection.shared?.correction(of: input, touches: typos.touches, in: context) else { return candidates }
    var first = candidates[0]
    var fixed = CandidateSuggestion(index: 0, label: "", text: word, additionalInfo: [Self.correctedInputKey: word])
    if isAllowed {
      first.isAutocomplete = false
      first.id = UUID()
      fixed.isAutocomplete = true
    }
    return [first, fixed] + candidates.dropFirst().filter { $0.text != word }
  }

  // MARK: 上屏和还原

  /// 执行一次按键。自动改过的记下来，好让删除键还原
  @MainActor
  func rememberingCorrection(for key: String, _ body: () -> Bool) -> Bool {
    undoable = nil
    let commits = key.count == 1 && " ,.?!:;，。？！：；、\r".contains(key) || (!asciiMode && Int(key) != nil)
    guard commits, !userInputKey.isEmpty else { return body() }
    let input = Rime.shared.getInputKeys(), kept = keptKey, before = commitText.count
    let isAutomatic = automatic != nil && key != "\r" && Int(key) == nil
    let wasOffered = automatic != nil || refused == input
    let handled = body()
    guard commitText.count > before, userInputKey.isEmpty else { return handled }
    if isAutomatic {
      undoable = UndoableCorrection(typed: input, inserted: String(commitText.dropFirst(before)))
    } else if wasOffered {
      KeptInputs.add(kept)
    }
    return handled
  }

  /// 英文：空格和标点前，把打错的词换成改好的，接着的符号仍由引擎处理
  @MainActor
  func applyEnglishCorrection(for text: String) {
    guard asciiMode, " ,.?!:;".contains(text), let word = automatic?.additionalInfo[Self.correctedInputKey] as? String else { return }
    _ = Rime.shared.replaceInputKeys(word, startPos: 0, count: Rime.shared.getInputKeys().utf8.count)
  }

  /// 选了候选栏里的一个：放着自动改好的不用，就是要原样
  @MainActor
  func noteChoice(_ suggestion: CandidateSuggestion) {
    undoable = nil
    if !suggestion.isCorrection, automatic != nil || (!userInputKey.isEmpty && refused == Rime.shared.getInputKeys()) { KeptInputs.add(keptKey) }
  }

  /// 按下删除时问一次：上一步是不是刚自动改过。问完就清掉
  @MainActor
  func takeUndoable() -> UndoableCorrection? {
    defer { undoable = nil }
    return userInputKey.isEmpty ? undoable : nil
  }

  /// 换回原来打的，继续编辑
  @MainActor
  func restore(_ typed: String) {
    reset()
    guard typed.allSatisfy({ Rime.shared.inputKey(String($0)) }) else { return reset() }
    refused = typed
    syncContext()
  }
}
