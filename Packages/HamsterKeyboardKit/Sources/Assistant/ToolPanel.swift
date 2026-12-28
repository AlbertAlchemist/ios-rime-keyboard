//
//  ToolPanel.swift
//
//  工具栏打开的面板，盖在按键区上。
//

import Combine
import HamsterKit
import HamsterUIKit
import UIKit

public enum ToolPanel: Equatable {
  case edit
  case clipboard
  case translate
  case voice
}

/// 面板里的圆角按钮，配色跟随系统键盘
final class PanelButton: UIButton {
  private let action: () -> Void

  init(_ title: String? = nil, symbol: String? = nil, size: CGFloat = 16, action: @escaping () -> Void) {
    self.action = action
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    if let symbol = symbol {
      setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size + 2)), for: .normal)
    }
    setTitle(title, for: .normal)
    titleLabel?.font = .systemFont(ofSize: size)
    titleLabel?.adjustsFontSizeToFitWidth = true
    titleLabel?.minimumScaleFactor = 0.6
    if symbol != nil, title != nil { titleEdgeInsets.left = 6 }
    setTitleColor(.label, for: .normal)
    setTitleColor(.tertiaryLabel, for: .disabled)
    tintColor = .label
    layer.cornerRadius = 8.5
    accessibilityLabel = title ?? symbol
    addAction(UIAction { [weak self] _ in self?.action() }, for: .touchUpInside)
    updateColor()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override var isHighlighted: Bool { didSet { updateColor() } }
  var isOn = false { didSet { updateColor() } }

  private func updateColor() {
    let pressed = isHighlighted
    let on = isOn
    backgroundColor = UIColor { traits in
      if on { return .systemBlue.withAlphaComponent(pressed ? 0.5 : 0.35) }
      let dark = traits.userInterfaceStyle == .dark
      return dark ? UIColor(white: 1, alpha: pressed ? 0.4 : 0.2) : UIColor(white: pressed ? 0.85 : 1, alpha: 1)
    }
  }
}

extension UIStackView {
  convenience init(_ axis: NSLayoutConstraint.Axis, spacing: CGFloat = 6, equal: Bool = true, _ views: [UIView]) {
    self.init(arrangedSubviews: views)
    self.axis = axis
    self.spacing = spacing
    self.distribution = equal ? .fillEqually : .fill
    translatesAutoresizingMaskIntoConstraints = false
  }
}

extension UIView {
  func pin(_ child: UIView, inset: CGFloat = 0) {
    child.translatesAutoresizingMaskIntoConstraints = false
    addSubview(child)
    NSLayoutConstraint.activate([
      child.topAnchor.constraint(equalTo: topAnchor, constant: inset),
      child.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
      child.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
      child.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
    ])
  }
}

// MARK: - 编辑

/// 全选、剪切、复制、粘贴与光标移动
final class EditPanelView: UIView {
  private let context: KeyboardContext
  private let hint = UILabel()
  private var allSelected = false { didSet { selectAllButton.isOn = allSelected } }
  private var isWorking = false

  private var proxy: UITextDocumentProxy { context.textDocumentProxy }
  private var whole: WholeDocument { WholeDocument(proxy: proxy) }

  private lazy var selectAllButton = PanelButton("全选", symbol: "selection.pin.in.out") { [weak self] in self?.selectAll() }

  init(context: KeyboardContext) {
    self.context = context
    super.init(frame: .zero)
    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .secondaryLabel
    hint.textAlignment = .center
    hint.text = "可以先在文章里选中一段，也可以直接点全选"

    let rows = UIStackView(.vertical, [
      UIStackView(.horizontal, [
        selectAllButton,
        PanelButton("剪切", symbol: "scissors") { [weak self] in self?.cut() },
        PanelButton("复制", symbol: "doc.on.doc") { [weak self] in self?.copyText() },
        PanelButton("粘贴", symbol: "doc.on.clipboard") { [weak self] in self?.paste() },
      ]),
      UIStackView(.horizontal, [
        PanelButton("开头", symbol: "arrow.left.to.line") { [weak self] in self?.run { await $0.moveToStart() } },
        PanelButton(symbol: "arrow.left") { [weak self] in self?.move(-1) },
        PanelButton(symbol: "arrow.right") { [weak self] in self?.move(1) },
        PanelButton("结尾", symbol: "arrow.right.to.line") { [weak self] in self?.run { await $0.moveToEnd() } },
      ]),
      UIStackView(.horizontal, [
        PanelButton("返回", symbol: "keyboard") { [weak self] in self?.context.toolPanel = nil },
        PanelButton("空格") { [weak self] in self?.type(" ") },
        PanelButton("换行", symbol: "return") { [weak self] in self?.type("\n") },
        PanelButton("删除", symbol: "delete.left") { [weak self] in self?.delete() },
      ]),
    ])
    pin(UIStackView(.vertical, spacing: 4, equal: false, [hint, rows]), inset: 6)
    hint.setContentHuggingPriority(.required, for: .vertical)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func run(_ work: @escaping (WholeDocument) async -> Void) {
    guard !isWorking else { return }
    isWorking = true
    Task { [weak self] in
      guard let self = self else { return }
      await work(self.whole)
      self.isWorking = false
    }
  }

  private func selectAll() {
    guard proxy.hasText else { return hint.text = "输入框是空的" }
    allSelected.toggle()
    hint.text = allSelected ? "已选中全部文字：点剪切、复制或删除" : "已取消全选"
  }

  private func copyText() {
    if let text = proxy.selectedText, !text.isEmpty, !allSelected { return save(text, "已复制选中的文字") }
    guard allSelected else { return hint.text = "先选中文字，或点全选" }
    run { [weak self] whole in
      let text = await whole.readAll()
      guard !text.isEmpty else { self?.hint.text = "这个 App 不让键盘读取文字"; return }
      self?.save(text, "已复制全部 \(text.count) 个字")
      self?.allSelected = false
    }
  }

  private func cut() {
    if let text = proxy.selectedText, !text.isEmpty, !allSelected {
      save(text, "已剪切选中的文字")
      return proxy.deleteBackward()
    }
    guard allSelected else { return hint.text = "先选中文字，或点全选" }
    run { [weak self] whole in
      let text = await whole.readAll()
      // 没读到就不删，免得丢字
      guard !text.isEmpty else { self?.hint.text = "这个 App 不让键盘读取文字，没有剪切"; return }
      self?.save(text, "已剪切全部 \(text.count) 个字")
      await whole.deleteAll()
      self?.allSelected = false
    }
  }

  private func delete() {
    guard allSelected else { return proxy.deleteBackward() }
    run { [weak self] whole in
      await whole.deleteAll()
      self?.allSelected = false
      self?.hint.text = "已删除全部文字"
    }
  }

  private func paste() {
    guard let text = UIPasteboard.general.string, !text.isEmpty else { return hint.text = "剪贴板里没有文字" }
    guard allSelected else { return proxy.insertText(text) }
    run { [weak self] whole in
      await whole.deleteAll()
      self?.proxy.insertText(text)
      self?.allSelected = false
    }
  }

  private func type(_ text: String) {
    allSelected = false
    proxy.insertText(text)
  }

  private func move(_ offset: Int) {
    allSelected = false
    proxy.adjustTextPosition(byCharacterOffset: proxy.spaceDragOffset(for: offset) ?? offset)
  }

  private func save(_ text: String, _ message: String) {
    UIPasteboard.general.string = text
    ClipboardRecorder.record(text)
    hint.text = message
  }
}

// MARK: - 剪贴板

@MainActor
enum ClipboardRecorder {
  /// 自己放进剪贴板的，直接记下，不必再读
  static func record(_ text: String) {
    guard AssistantSettings.recordClipboard else { return }
    var history = ClipboardHistory()
    history.add(text)
    AssistantSettings.pasteboardChangeCount = UIPasteboard.general.changeCount
  }

  /// 剪贴板变了才读取。先比编号，没变就不会触发系统的粘贴提示
  static func check() {
    let pasteboard = UIPasteboard.general
    guard AssistantSettings.recordClipboard, pasteboard.changeCount != AssistantSettings.pasteboardChangeCount else { return }
    AssistantSettings.pasteboardChangeCount = pasteboard.changeCount
    guard pasteboard.hasStrings, let text = pasteboard.string else { return }
    var history = ClipboardHistory()
    history.add(text)
  }
}

final class ClipboardPanelView: UIView, UITableViewDataSource, UITableViewDelegate {
  private let context: KeyboardContext
  private let table = UITableView(frame: .zero, style: .plain)
  private let empty = UILabel()
  private var history: ClipboardHistory
  private var confirmsClear = false

  private lazy var clearButton = PanelButton("清空", symbol: "trash", size: 14) { [weak self] in self?.clear() }

  init(context: KeyboardContext) {
    self.context = context
    ClipboardRecorder.check()
    self.history = ClipboardHistory()
    super.init(frame: .zero)

    table.dataSource = self
    table.delegate = self
    table.backgroundColor = .clear
    table.rowHeight = 44
    table.register(UITableViewCell.self, forCellReuseIdentifier: "text")

    empty.text = AssistantSettings.recordClipboard ? "还没有复制过文字" : "剪贴板历史已在 App 里关闭"
    empty.textColor = .secondaryLabel
    empty.font = .systemFont(ofSize: 14)
    empty.textAlignment = .center

    let bar = UIStackView(.horizontal, [
      PanelButton("返回", symbol: "keyboard", size: 14) { [weak self] in self?.context.toolPanel = nil },
      clearButton,
      PanelButton("删除", symbol: "delete.left", size: 14) { [weak self] in self?.context.textDocumentProxy.deleteBackward() },
    ])
    bar.heightAnchor.constraint(equalToConstant: 38).isActive = true
    pin(UIStackView(.vertical, spacing: 4, equal: false, [table, bar]), inset: 6)
    update()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func update() {
    table.backgroundView = history.items.isEmpty ? empty : nil
    clearButton.isEnabled = !history.items.isEmpty
    table.reloadData()
  }

  private func clear() {
    guard confirmsClear else {
      confirmsClear = true
      clearButton.setTitle("再点一次清空", for: .normal)
      return
    }
    confirmsClear = false
    clearButton.setTitle("清空", for: .normal)
    history.removeAll()
    update()
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { history.items.count }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "text", for: indexPath)
    var content = cell.defaultContentConfiguration()
    content.text = history.items[indexPath.row].replacingOccurrences(of: "\n", with: " ")
    content.textProperties.numberOfLines = 1
    content.textProperties.font = .systemFont(ofSize: 15)
    cell.contentConfiguration = content
    cell.backgroundColor = .clear
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    context.textDocumentProxy.insertText(history.items[indexPath.row])
  }

  func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
    let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
      self?.history.remove(at: indexPath.row)
      self?.update()
      done(true)
    }
    return UISwipeActionsConfiguration(actions: [delete])
  }
}

// MARK: - 翻译

final class TranslatePanelView: UIView {
  private let context: KeyboardContext
  private let openApp: () -> Void
  private let sourceLabel = UILabel()
  private let result = UITextView()
  private var task: Task<Void, Never>?
  private var source = ""
  /// 原文是选中的，还是光标前的一段
  private var isSelection = false

  private lazy var languages: UISegmentedControl = {
    let control = UISegmentedControl(items: TranslateTarget.allCases.map(\.title))
    control.selectedSegmentIndex = TranslateTarget.allCases.firstIndex { $0.rawValue == AssistantSettings.translateTarget } ?? 0
    control.addAction(UIAction { [weak self] action in
      guard let index = (action.sender as? UISegmentedControl)?.selectedSegmentIndex else { return }
      AssistantSettings.translateTarget = TranslateTarget.allCases[index].rawValue
      self?.translate()
    }, for: .valueChanged)
    return control
  }()

  private lazy var replaceButton = PanelButton("替换原文", size: 15) { [weak self] in self?.replace() }
  private lazy var insertButton = PanelButton("插入", size: 15) { [weak self] in self?.insert() }
  private lazy var copyButton = PanelButton("复制", size: 15) { [weak self] in self?.copyResult() }

  init(context: KeyboardContext, openApp: @escaping () -> Void) {
    self.context = context
    self.openApp = openApp
    super.init(frame: .zero)

    sourceLabel.font = .systemFont(ofSize: 13)
    sourceLabel.textColor = .secondaryLabel
    sourceLabel.numberOfLines = 2
    result.isEditable = false
    result.isSelectable = false
    result.font = .systemFont(ofSize: 16)
    result.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : .white }
    result.layer.cornerRadius = 8.5

    let bar = UIStackView(.horizontal, [
      PanelButton("返回", size: 15) { [weak self] in self?.context.toolPanel = nil },
      copyButton, insertButton, replaceButton,
    ])
    bar.heightAnchor.constraint(equalToConstant: 40).isActive = true
    pin(UIStackView(.vertical, equal: false, [languages, sourceLabel, result, bar]), inset: 6)
    translate()
  }

  deinit { task?.cancel() }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private var hasResult = false {
    didSet { [replaceButton, insertButton, copyButton].forEach { $0.isEnabled = hasResult } }
  }

  private func translate() {
    task?.cancel()
    hasResult = false
    let proxy = context.textDocumentProxy
    let selected = proxy.selectedText ?? ""
    isSelection = !selected.isEmpty
    source = isSelection ? selected : (proxy.documentContextBeforeInput ?? "")
    let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      sourceLabel.text = "没有要翻译的文字"
      result.text = "先打好字，或在文章里选中一段，再点翻译。"
      return
    }
    sourceLabel.text = (isSelection ? "选中的：" : "光标前的：") + text
    guard !AssistantSettings.apiKey.isEmpty else {
      result.text = "还没填 API Key。请打开 App 的「翻译与语音」填写。"
      return
    }
    result.text = "翻译中…"
    let target = TranslateTarget(rawValue: AssistantSettings.translateTarget) ?? .auto
    task = Task { [weak self] in
      do {
        let translated = try await AssistantClient().translate(text, to: target)
        guard !Task.isCancelled else { return }
        self?.result.text = translated
        self?.hasResult = true
      } catch {
        guard !Task.isCancelled else { return }
        self?.result.text = "没翻译成：\(error.localizedDescription)"
      }
    }
  }

  private func replace() {
    let proxy = context.textDocumentProxy
    if isSelection {
      // 选中的文字没变才替换
      guard proxy.selectedText == source else { return changed() }
    } else {
      guard proxy.documentContextBeforeInput == source else { return changed() }
      for _ in 0 ..< source.count { proxy.deleteBackward() }
    }
    proxy.insertText(result.text)
    context.toolPanel = nil
  }

  private func changed() {
    sourceLabel.text = "原文已经变了，请重新翻译，或点「插入」"
  }

  private func insert() {
    // 有选中的文字时直接插入会把它盖掉，先把光标移到后面
    let proxy = context.textDocumentProxy
    if proxy.selectedText?.isEmpty == false { proxy.adjustTextPosition(byCharacterOffset: 1) }
    proxy.insertText(result.text)
    context.toolPanel = nil
  }

  private func copyResult() {
    UIPasteboard.general.string = result.text
    ClipboardRecorder.record(result.text)
    sourceLabel.text = "译文已复制"
  }
}

// MARK: - 语音

final class VoicePanelView: UIView {
  private let context: KeyboardContext
  private let voice: VoiceInput
  private let title = UILabel()
  private let detail = UILabel()
  private let circle = UIView()
  private let icon = UIImageView()
  private let bar: UIStackView
  private let mainButton: PanelButton
  private var subscriptions = Set<AnyCancellable>()

  init(context: KeyboardContext, voice: VoiceInput, openApp: @escaping () -> Void) {
    self.context = context
    self.voice = voice
    mainButton = PanelButton("说完了", size: 15) {
      switch voice.state {
      case .opening, .listening: voice.finish()
      case .failed(_, needsApp: true): openApp()
      default: voice.start(holding: false)
      }
    }
    bar = UIStackView(.horizontal, [
      PanelButton("取消", size: 15) {
        voice.cancel()
        context.toolPanel = nil
      },
      mainButton,
    ])
    super.init(frame: .zero)

    title.font = .systemFont(ofSize: 17, weight: .medium)
    title.textAlignment = .center
    detail.font = .systemFont(ofSize: 13)
    detail.textColor = .secondaryLabel
    detail.textAlignment = .center
    detail.numberOfLines = 2
    circle.layer.cornerRadius = 32
    icon.image = UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26))
    icon.tintColor = .white
    icon.contentMode = .center

    [circle, icon, title, detail].forEach {
      $0.translatesAutoresizingMaskIntoConstraints = false
      addSubview($0)
    }
    addSubview(bar)
    NSLayoutConstraint.activate([
      title.topAnchor.constraint(equalTo: topAnchor, constant: 14),
      title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
      detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
      detail.trailingAnchor.constraint(equalTo: title.trailingAnchor),
      circle.centerXAnchor.constraint(equalTo: centerXAnchor),
      circle.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 8),
      circle.widthAnchor.constraint(equalToConstant: 64),
      circle.heightAnchor.constraint(equalToConstant: 64),
      icon.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
      icon.centerYAnchor.constraint(equalTo: circle.centerYAnchor),
      bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
      bar.heightAnchor.constraint(equalToConstant: 42),
    ])

    voice.$state.combineLatest(voice.$willCancel)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.show($0, willCancel: $1) }
      .store(in: &subscriptions)
    voice.$level
      .receive(on: DispatchQueue.main)
      .sink { [weak self] level in
        UIView.animate(withDuration: 0.12) { self?.circle.transform = CGAffineTransform(scaleX: 1 + level * 0.6, y: 1 + level * 0.6) }
      }
      .store(in: &subscriptions)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func show(_ state: VoiceInput.State, willCancel: Bool) {
    let holding = voice.isHolding
    bar.isHidden = holding
    circle.backgroundColor = willCancel ? .systemRed : .systemBlue
    mainButton.isEnabled = true
    switch state {
    case .idle:
      title.text = "准备说话"
      detail.text = "点「开始」说话"
      mainButton.setTitle("开始", for: .normal)
      circle.backgroundColor = .systemGray
    case .opening:
      title.text = "正在打开麦克风…"
      detail.text = nil
      mainButton.setTitle("说完了", for: .normal)
      circle.backgroundColor = .systemGray
    case .listening:
      title.text = willCancel ? "松开取消" : "正在听…"
      detail.text = holding ? (willCancel ? nil : "松开结束，上滑取消") : "最长一分钟"
      mainButton.setTitle("说完了", for: .normal)
    case .recognizing:
      title.text = "识别中…"
      detail.text = nil
      mainButton.isEnabled = false
      circle.backgroundColor = .systemGray
    case .failed(let message, let needsApp):
      title.text = message
      detail.text = needsApp ? "请打开 App 的「翻译与语音」检查 Key 和麦克风权限" : nil
      mainButton.setTitle(needsApp ? "打开 App" : "重说一次", for: .normal)
      circle.backgroundColor = .systemGray
    }
  }
}
