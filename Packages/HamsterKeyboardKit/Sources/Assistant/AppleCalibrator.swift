import Foundation
import HamsterKit

/// 打字停顿时，让 Apple 智能按上文校准首选。
///
/// 先后次序：手动固定的顺序、输入记忆里一直用的写法 > Apple 智能 > 语言模型和词频。
/// 打字从不等它：继续打字就作废，回来得晚也不换。
@MainActor
final class AppleCalibrator {
  /// 带着这个标记的候选是 Apple 智能挑的
  nonisolated static let mark = "apple"
  /// 输入记忆，测试时换成临时的
  static var defaults = UserDefaults.hamster
  private static let name = "appleJudge.memory"

  private unowned let rime: RimeContext
  private var work: Task<Void, Never>?
  /// 出错后歇一会儿，免得一直被系统拒绝
  private var restsUntil = Date.distantPast

  var textBefore: () -> String = { "" }
  var canReorder: () -> Bool = { true }
  /// 停多久才问
  var pause: UInt64 = 180_000_000
  var isReady: () -> Bool = { AppleJudge.problem == nil }
  var choose: (_ context: String, _ options: [String]) async throws -> String? = AppleJudge.choose

  init(rime: RimeContext) { self.rime = rime }

  /// 提前把模型叫醒，第一次才不会慢
  func prepare() {
    guard AssistantSettings.usesAppleJudge else { return cancel() }
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *), isReady() { Task.detached(priority: .utility) { AppleJudge.warmUp() } }
    #endif
  }

  func cancel() {
    work?.cancel()
    work = nil
    replaced = nil
  }

  func inputChanged() {
    cancel()
    typed = rime.getInputKeys()
    guard AssistantSettings.usesAppleJudge, rime.acceptsPinyin, Date() > restsUntil,
          let first = rime.suggestions.first, first.index >= 0, first.isAutocomplete, first.text.count >= 2,
          // 已经选定前几个字的、光标在中间的不管
          !rime.userInputKey.isEmpty, rime.userInputKey.unicodeScalars.allSatisfy(\.isASCII) else { return }
    let input = rime.getInputKeys()
    guard rime.getCaretPosition() == input.utf8.count, PinnedCandidates[input].isEmpty else { return }
    let others = rime.suggestions.dropFirst().prefix(8).filter { !$0.isCorrection }.map(\.text)
    var options = AppleJudge.options(first: first.text, others: others)
    // 输入记忆已经认定首选时，只看人称：每次说的人不一样，记忆帮不上
    if Self.isSettled(first.text, for: input) { options = options.filter { AppleJudge.onlyPersonDiffers($0, first.text) } }
    guard options.count > 1 else { return }

    let typing = rime.userInputKey
    work = Task { [weak self, pause] in
      try? await Task.sleep(nanoseconds: pause)
      guard !Task.isCancelled, let self = self else { return }
      guard self.isReady() else { return self.note("没有问：\(AppleJudge.problem ?? "现在不能用")") }
      let context = AppleJudge.context(self.textBefore(), typing: typing)
      guard context.count >= 2 else { return }
      let start = Date()
      do {
        let answer = try await self.choose(context, options)
        guard !Task.isCancelled else { return }
        self.note("用时 \(Int(Date().timeIntervalSince(start) * 1000)) 毫秒，\(answer == nil || answer == first.text ? "没有改动" : "换了首选")")
        guard let answer = answer, answer != first.text, AssistantSettings.usesAppleJudge, self.canReorder(),
              self.rime.getInputKeys() == input, self.rime.suggestions.first?.id == first.id else { return }
        let old = self.rime.suggestions, new = Self.putting(answer, first: old)
        self.replaced = (old, new[0].id, Date())
        self.rime.suggestions = new
      } catch {
        guard !Task.isCancelled else { return }
        self.restsUntil = Date().addingTimeInterval(10)
        self.note("没有成功：\(String(describing: error).prefix(80))")
      }
    }
  }

  private func note(_ text: String) {
    let time = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
    AssistantSettings.appleJudgeNote = "\(time) \(text)"
  }

  /// 挑中的排到最前；引擎里没有的写法就补一个
  static func putting(_ text: String, first list: [CandidateSuggestion]) -> [CandidateSuggestion] {
    var rest = list
    var item = rest.firstIndex { $0.text == text && !$0.isCorrection }.map { rest.remove(at: $0) }
      ?? CandidateSuggestion(index: -1, label: "", text: text)
    item.id = UUID()
    item.additionalInfo[mark] = true
    return RimeContext.renumbered([item] + rest, highlightsFirst: true)
  }

  // MARK: 刚换上的一瞬间

  /// 手指已经按下去的人看到的还是原来的词。刚换上就来了空格、标点或点选，先换回去再执行
  var grace: TimeInterval = 0.3
  private var replaced: (list: [CandidateSuggestion], new: UUID, time: Date)?

  func undoIfTooSoon() {
    guard let replaced = replaced else { return }
    self.replaced = nil
    guard Date().timeIntervalSince(replaced.time) < grace, rime.suggestions.first?.id == replaced.new else { return }
    rime.suggestions = replaced.list
  }

  // MARK: 输入记忆

  /// 一串拼音用过哪些写法，各几次。自己改选的算两次
  private var typed = ""
  private var weight = 1

  func selected(_ suggestion: CandidateSuggestion, at position: Int) {
    cancel()
    weight = position > 0 && !suggestion.isCorrection ? 2 : 1
  }

  /// 上屏了，记下这串拼音用的是哪个写法
  func committed(_ text: String) {
    defer { typed = ""; weight = 1 }
    let word = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces).union(.symbols))
    guard AssistantSettings.usesAppleJudge, !typed.isEmpty, (2 ... 12).contains(word.count), word.unicodeScalars.allSatisfy(\.properties.isIdeographic) else { return }
    var all = Self.memory
    if all.count >= 1500, all[typed] == nil { all.keys.prefix(500).forEach { all[$0] = nil } }
    all[typed, default: [:]][word, default: 0] += weight
    Self.defaults.set(all, forKey: Self.name)
  }

  private static var memory: [String: [String: Int]] { defaults.dictionary(forKey: name) as? [String: [String: Int]] ?? [:] }

  /// 这串拼音一直只用这一个写法，就听输入记忆的；两种写法都用过，才需要看前文
  static func isSettled(_ text: String, for input: String) -> Bool {
    guard let used = memory[input], used.count == 1 else { return false }
    return used[text, default: 0] >= 2
  }

  static func forget(_ text: String, for input: String) {
    var all = memory
    guard all[input]?.removeValue(forKey: text) != nil else { return }
    if all[input]?.isEmpty == true { all[input] = nil }
    defaults.set(all, forKey: name)
  }
}

public extension RimeContext {
  /// 开关变了以后叫一次
  @MainActor func calibratorPrepare() { calibrator.prepare() }
}
