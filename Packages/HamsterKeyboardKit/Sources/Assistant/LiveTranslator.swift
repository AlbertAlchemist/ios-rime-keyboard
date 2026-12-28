//
//  LiveTranslator.swift
//
//  边打边译：打的字进键盘上方的翻译框，译文以「标记文字」的形式写进 App 的输入框，
//  每次整段替换，不用逐字退格，不会碰到输入框里原有的内容。
//

import Combine
import HamsterKit
import UIKit

/// 翻译框里的文字。翻译时键盘把它当作输入框
public final class TranslationBuffer: NSObject, UITextDocumentProxy, ObservableObject {
  /// 已经上屏的文字，不含正在拼的编码
  @Published public private(set) var text = ""
  /// 正在拼的编码
  @Published public private(set) var marked = ""
  /// 光标位置，按 UTF-16 计，和系统一致
  @Published public private(set) var cursor = 0

  /// App 的输入框。翻译框空着时，删除、移动光标仍作用在它上面
  var host: () -> UITextDocumentProxy? = { nil }
  var onEdit: () -> Void = {}
  var onReturn: () -> Void = {}

  public let documentIdentifier = UUID()
  public var documentInputMode: UITextInputMode? { host()?.documentInputMode }
  public var selectedText: String? { nil }
  public var hasText: Bool { !text.isEmpty || !marked.isEmpty }

  var before: String { String(decoding: Array(text.utf16)[..<cursor], as: UTF16.self) }
  var after: String { String(decoding: Array(text.utf16)[cursor...], as: UTF16.self) }

  public var documentContextBeforeInput: String? { text.isEmpty ? host()?.documentContextBeforeInput : before }
  public var documentContextAfterInput: String? { text.isEmpty ? host()?.documentContextAfterInput : after }

  public func insertText(_ new: String) {
    // 回车是「译完上屏」，不进翻译框
    let content = new.filter { !$0.isNewline }
    let isReturn = content.count != new.count && content.isEmpty
    marked = ""
    if !content.isEmpty { set(before + content, after) }
    if isReturn { onReturn() }
  }

  public func deleteBackward() {
    guard !text.isEmpty else { host()?.deleteBackward(); return }
    guard cursor > 0 else { return }
    set(String(before.dropLast()), after)
  }

  public func adjustTextPosition(byCharacterOffset offset: Int) {
    guard !text.isEmpty else { host()?.adjustTextPosition(byCharacterOffset: offset); return }
    let target = min(max(cursor + offset, 0), text.utf16.count)
    // 不停在一个字的中间（表情占两格）
    let index = text.utf16.index(text.startIndex, offsetBy: target)
    let range = index == text.endIndex ? nil : text.rangeOfComposedCharacterSequence(at: index)
    let aligned = range.map { $0.lowerBound == index ? index : (offset > 0 ? $0.upperBound : $0.lowerBound) } ?? index
    cursor = text.utf16.distance(from: text.startIndex, to: aligned)
  }

  public func setMarkedText(_ markedText: String, selectedRange: NSRange) { marked = markedText }
  public func unmarkText() { marked = "" }

  func replace(with new: String) {
    marked = ""
    text = new
    cursor = new.utf16.count
  }

  private func set(_ before: String, _ after: String) {
    text = before + after
    cursor = before.utf16.count
    onEdit()
  }

  // 键盘外观跟随 App 的输入框
  public var keyboardType: UIKeyboardType { get { host()?.keyboardType ?? .default } set {} }
  public var returnKeyType: UIReturnKeyType { get { host()?.returnKeyType ?? .default } set {} }
  public var keyboardAppearance: UIKeyboardAppearance { get { host()?.keyboardAppearance ?? .default } set {} }
  public var autocapitalizationType: UITextAutocapitalizationType { get { host()?.autocapitalizationType ?? .none } set {} }
}

@MainActor
public final class LiveTranslator: ObservableObject {
  @Published public private(set) var isActive = false
  @Published public private(set) var isBusy = false
  @Published public private(set) var message: String?
  @Published public private(set) var target = TranslateTarget(rawValue: AssistantSettings.translateTarget) ?? .auto

  public let buffer = TranslationBuffer()
  public var host: () -> UITextDocumentProxy? = { nil }
  public var translate: (String, TranslateTarget) async throws -> String = { try await AssistantClient().translate($0, to: $1) }
  /// 键盘没开「允许完全访问」时，系统不让联网，也读不到 Key
  public var hasAccess: () -> Bool = { true }
  /// 停下来多久才翻译
  public var delay: TimeInterval = 0.45

  /// App 输入框里现在的译文，还没定下来
  private(set) var output = ""
  /// 译文对应的原文
  private var translated = ""
  /// 开始时选中的文字，取消时放回去
  private var original: String?
  private var task: Task<Void, Never>?
  private enum Ending { case keep, close }
  private var ending: Ending?
  /// 写入后确实能在光标前读到译文；之后读不到就说明光标被移走了
  private var isVisible = false

  public init() {
    buffer.host = { [weak self] in MainActor.assumeIsolated { self?.host() } }
    buffer.onEdit = { [weak self] in MainActor.assumeIsolated { self?.edited() } }
    buffer.onReturn = { [weak self] in MainActor.assumeIsolated { self?.commit() } }
  }

  // MARK: - 开关

  public func start() {
    guard !isActive else { return }
    reset()
    let selected = host()?.selectedText ?? ""
    isActive = true
    guard !selected.isEmpty else { return }
    // 选中了文字就直接翻译它
    original = selected
    buffer.replace(with: selected.replacingOccurrences(of: "\n", with: " "))
    edited()
  }

  /// 译文留在输入框里，关掉翻译
  public func finish() {
    guard isActive else { return }
    guard !source.isEmpty else { return close() }
    settle(.close)
  }

  /// 撤掉译文，关掉翻译
  public func cancel() {
    guard isActive else { return }
    if !output.isEmpty {
      host()?.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
      if let original = original { host()?.insertText(original) }
    }
    close()
  }

  /// 键盘要收起了，来不及再等网络，已有的译文留下
  public func suspend() {
    guard isActive else { return }
    if !output.isEmpty { host()?.unmarkText() }
    close()
  }

  private func close() {
    reset()
    isActive = false
  }

  private func reset() {
    task?.cancel()
    task = nil
    buffer.replace(with: "")
    output = ""
    translated = ""
    original = nil
    ending = nil
    isBusy = false
    message = nil
    isVisible = false
  }

  public func nextTarget() {
    let all = TranslateTarget.allCases
    target = all[(all.firstIndex(of: target)! + 1) % all.count]
    AssistantSettings.translateTarget = target.rawValue
    translated = ""
    edited()
  }

  // MARK: - 翻译

  private var source: String { buffer.text.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// 回车：译文定下来，接着打下一句；翻译框空着时就是普通的回车
  private func commit() {
    guard !source.isEmpty else { host()?.insertText("\n"); return }
    settle(.keep)
  }

  private func settle(_ ending: Ending) {
    if translated == source { return end(ending) }
    self.ending = ending
    request(after: 0)
  }

  private func end(_ ending: Ending) {
    host()?.unmarkText()
    ending == .close ? close() : reset()
  }

  private func edited() {
    ending = nil
    dropMovedOutput()
    guard !source.isEmpty else {
      task?.cancel()
      isBusy = false
      message = nil
      translated = ""
      if !output.isEmpty { write("") }
      return
    }
    guard source != translated else {
      task?.cancel()
      isBusy = false
      return
    }
    request(after: delay)
  }

  private func request(after delay: TimeInterval) {
    task?.cancel()
    let source = source, target = target
    task = Task { [weak self] in
      if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
      guard !Task.isCancelled, let self = self else { return }
      self.isBusy = true
      self.message = nil
      do {
        guard self.hasAccess() else { throw AssistantError.noAccess }
        let result = try await self.translate(source, target)
        guard !Task.isCancelled else { return }
        self.isBusy = false
        self.translated = source
        self.write(result)
        if let ending = self.ending { self.end(ending) }
      } catch {
        guard !Task.isCancelled else { return }
        self.isBusy = false
        self.ending = nil
        self.message = error.localizedDescription
      }
    }
  }

  private func write(_ text: String) {
    output = text
    host()?.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0))
    isVisible = false
    guard !text.isEmpty else { return }
    after(0.2) { $0.isVisible = $0.output == text && $0.canSeeOutput }
  }

  private func after(_ delay: TimeInterval, _ action: @escaping (LiveTranslator) -> Void) {
    Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
      if let self = self, self.isActive { action(self) }
    }
  }

  // MARK: - App 那边的变化

  private var canSeeOutput: Bool {
    let line = output.components(separatedBy: "\n").last ?? ""
    return !line.isEmpty && (host()?.documentContextBeforeInput ?? "").hasSuffix(line)
  }

  /// 光标前后读得到别的内容，才算真的移走了；什么都读不到时不下结论
  private var hasMoved: Bool {
    guard !canSeeOutput else { return false }
    let host = host()
    return host?.documentContextBeforeInput?.isEmpty == false || host?.documentContextAfterInput?.isEmpty == false
  }

  /// 在文章里点了别处：系统会把译文定下来，后面打的算新的一句
  private func dropMovedOutput() {
    guard isVisible, !output.isEmpty, hasMoved else { return }
    let text = buffer.text
    if !translated.isEmpty, text.hasPrefix(translated) { buffer.replace(with: String(text.dropFirst(translated.count))) }
    output = ""
    translated = ""
    original = nil
    isVisible = false
  }

  /// 输入框被清空，多半是点了 App 里的发送
  public func hostChanged() {
    guard isActive, !output.isEmpty else { return }
    let text = output
    after(0.2) { if $0.output == text, $0.host()?.hasText == false { $0.reset() } }
  }
}

// MARK: - 界面

/// 工具栏上方的翻译框
final class TranslateStrip: UIView {
  private let translator: LiveTranslator
  private let sourceLabel = UILabel()
  private let statusLabel = UILabel()
  private var subscriptions = Set<AnyCancellable>()

  private lazy var cancelButton = button(symbol: "xmark", label: "取消翻译") { $0.cancel() }
  private lazy var targetButton = button(label: "译成哪种语言") { $0.nextTarget() }
  private lazy var doneButton = button(symbol: "checkmark", label: "完成翻译") { $0.finish() }

  init(translator: LiveTranslator) {
    self.translator = translator
    super.init(frame: .zero)
    clipsToBounds = true
    layer.cornerRadius = KeyboardStyle.current.radius
    layer.cornerCurve = .continuous

    sourceLabel.font = .systemFont(ofSize: 17)
    sourceLabel.lineBreakMode = .byTruncatingHead
    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabel
    [cancelButton, targetButton, doneButton].forEach { $0.tintColor = .label }
    doneButton.tintColor = .systemBlue
    targetButton.titleLabel?.font = .systemFont(ofSize: 14)

    let labels = UIStackView(.vertical, spacing: 1, equal: false, [sourceLabel, statusLabel])
    let row = UIStackView(.horizontal, spacing: 0, equal: false, [cancelButton, labels, targetButton, doneButton])
    row.alignment = .center
    addSubview(row)
    let bottom = row.bottomAnchor.constraint(equalTo: bottomAnchor)
    bottom.priority = .defaultHigh
    NSLayoutConstraint.activate([
      row.topAnchor.constraint(equalTo: topAnchor), bottom,
      row.leadingAnchor.constraint(equalTo: leadingAnchor),
      row.trailingAnchor.constraint(equalTo: trailingAnchor),
      cancelButton.widthAnchor.constraint(equalToConstant: 42),
      targetButton.widthAnchor.constraint(equalToConstant: 48),
      doneButton.widthAnchor.constraint(equalToConstant: 46),
    ])

    let buffer = translator.buffer
    buffer.$text.combineLatest(buffer.$marked, buffer.$cursor)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.showSource() }
      .store(in: &subscriptions)
    translator.$isBusy.combineLatest(translator.$message, translator.$target)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] busy, message, target in
        self?.statusLabel.text = message ?? (busy ? "翻译中…" : nil)
        self?.statusLabel.textColor = message == nil ? .secondaryLabel : .systemRed
        self?.statusLabel.isHidden = message == nil && !busy
        self?.targetButton.setTitle(target.title, for: .normal)
      }
      .store(in: &subscriptions)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func button(symbol: String? = nil, label: String, action: @escaping (LiveTranslator) -> Void) -> UIButton {
    let button = UIButton(type: .system)
    if let symbol = symbol {
      button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15)), for: .normal)
    }
    button.accessibilityLabel = label
    button.addAction(UIAction { [weak self] _ in self.map { action($0.translator) } }, for: .touchUpInside)
    button.heightAnchor.constraint(equalToConstant: 40).isActive = true
    return button
  }

  private func showSource() {
    let buffer = translator.buffer
    let text = NSMutableAttributedString()
    func add(_ string: String, _ color: UIColor, underline: Bool = false) {
      text.append(NSAttributedString(string: string, attributes: [.foregroundColor: color, .underlineStyle: underline ? NSUnderlineStyle.single.rawValue : 0]))
    }
    if buffer.hasText {
      add(buffer.before, .label)
      add(buffer.marked, .label, underline: true)
      add("|", .systemBlue)
      add(buffer.after, .label)
    } else {
      add("|", .systemBlue)
      add("输入要翻译的文字", .tertiaryLabel)
    }
    sourceLabel.attributedText = text
  }
}
