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
  case more
  case edit
  case clipboard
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

extension UIColor {
  /// 系统键盘的灰底
  static func keyboardBackdrop(dark: Bool) -> UIColor {
    dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.83, blue: 0.86, alpha: 1)
  }

  /// 候选栏和面板的不透明底色
  static func keyboardPlate(dark: Bool, opaque: Bool = false) -> UIColor {
    let style = KeyboardStyle.current, skin = Skin.current
    var color = skin?.color(\.plate, dark: dark) ?? plate(style, dark: dark)
    // 有背景图时透出来一些
    if skin?.background?.image != nil, skin?.color(\.plate, dark: dark) == nil { color = color.withAlphaComponent(0.55) }
    return opaque ? color.withAlphaComponent(1) : color
  }

  private static func plate(_ style: KeyboardStyle, dark: Bool) -> UIColor {
    dark
      ? KeyboardStyle.color(style.plateDark) ?? UIColor(white: 0.16, alpha: 1)
      : KeyboardStyle.color(style.plateLight) ?? UIColor(red: 0.89, green: 0.90, blue: 0.92, alpha: 1)
  }
}

extension UIScrollView {
  /// iOS 26 起滚动内容靠近边缘会被系统虚化，候选词不需要
  func hideEdgeEffects() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect].forEach { $0.isHidden = true }
    }
    #endif
  }
}

// MARK: - 更多

/// 没有直接显示在工具栏上的功能
final class MorePanelView: UIView {
  init(items: [KeyboardTool], isEnglish: Bool, isTraditional: Bool, perform: @escaping (KeyboardTool) -> Void) {
    super.init(frame: .zero)
    let columns = 3
    let buttons: [UIView] = items.map { item in
      var title = item.title
      if item == .language { title = isEnglish ? "换成中文" : "换成英文" }
      if item == .script { title = isTraditional ? "换成简体" : "换成繁体" }
      if item == .apple { title = AssistantSettings.usesAppleJudge ? "关 Apple 智能" : "开 Apple 智能" }
      return PanelButton(title, symbol: item.symbol) { perform(item) }
    }
    let rows = stride(from: 0, to: buttons.count, by: columns).map { start -> UIStackView in
      var row = Array(buttons[start ..< min(start + columns, buttons.count)])
      while row.count < columns { row.append(UIView()) }
      return UIStackView(.horizontal, row)
    }
    let grid = UIStackView(.vertical, rows)
    addSubview(grid)
    NSLayoutConstraint.activate([
      grid.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      grid.heightAnchor.constraint(equalToConstant: CGFloat(rows.count) * 60 - 6),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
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

// MARK: - 语音

/// 白圈里的麦克风，慢慢一胀一缩：说完了，还在修改。点一下就停
@MainActor final class RevisingMark {
  private let disc = UIView()

  func show(on button: UIButton, size: CGFloat) {
    guard disc.superview !== button else { return }
    hide()
    disc.isUserInteractionEnabled = false
    disc.backgroundColor = .white
    disc.layer.cornerRadius = size / 2
    disc.translatesAutoresizingMaskIntoConstraints = false
    button.insertSubview(disc, at: 0)
    NSLayoutConstraint.activate([
      disc.centerXAnchor.constraint(equalTo: button.centerXAnchor),
      disc.centerYAnchor.constraint(equalTo: button.centerYAnchor),
      disc.widthAnchor.constraint(equalToConstant: size),
      disc.heightAnchor.constraint(equalToConstant: size),
    ])
    if let image = button.imageView { button.bringSubviewToFront(image) }
    let breath = CABasicAnimation(keyPath: "transform.scale")
    breath.fromValue = 0.92
    breath.toValue = 1.08
    breath.duration = 0.7
    breath.autoreverses = true
    breath.repeatCount = .infinity
    breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    breath.isRemovedOnCompletion = false
    disc.layer.add(breath, forKey: "breath")
  }

  func hide() {
    disc.layer.removeAllAnimations()
    disc.removeFromSuperview()
  }
}

/// 只有一个麦克风：淡蓝色从小长大，长好了就是在听；红色是松开取消，白色在修改。点它开始或说完，再点工具栏的麦克风关掉
final class VoicePanelView: UIView {
  private let context: KeyboardContext
  private let voice: VoiceInput
  private let openApp: () -> Void
  /// 只在要去处理的错误时有字
  private let problem = UILabel()
  let circle = UIButton(type: .custom)
  private let revising = RevisingMark()
  private var subscriptions = Set<AnyCancellable>()
  /// 没有声音时的大小
  private var size: CGFloat = 0.8
  private var level: CGFloat = 0

  init(context: KeyboardContext, voice: VoiceInput, openApp: @escaping () -> Void) {
    self.context = context
    self.voice = voice
    self.openApp = openApp
    super.init(frame: .zero)

    problem.font = .systemFont(ofSize: 15)
    problem.textColor = .secondaryLabel
    problem.textAlignment = .center
    problem.numberOfLines = 2
    circle.layer.cornerRadius = 38
    circle.tintColor = .white
    circle.adjustsImageWhenHighlighted = false
    circle.addAction(UIAction { [weak self] _ in self?.tap() }, for: .touchUpInside)

    [circle, problem].forEach {
      $0.translatesAutoresizingMaskIntoConstraints = false
      addSubview($0)
    }
    NSLayoutConstraint.activate([
      circle.centerXAnchor.constraint(equalTo: centerXAnchor),
      circle.centerYAnchor.constraint(equalTo: centerYAnchor),
      circle.widthAnchor.constraint(equalToConstant: 76),
      circle.heightAnchor.constraint(equalToConstant: 76),
      problem.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
      problem.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
      problem.bottomAnchor.constraint(equalTo: circle.topAnchor, constant: -14),
    ])

    voice.$state.combineLatest(voice.$willCancel, voice.$canConfirm)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.show($0, willCancel: $1, hasText: $2) }
      .store(in: &subscriptions)
    voice.$level
      .receive(on: DispatchQueue.main)
      .sink { [weak self] level in
        guard let self = self, self.level != level else { return }
        self.level = level
        UIView.animate(withDuration: 0.12, delay: 0, options: .allowUserInteraction) { self.resize() }
      }
      .store(in: &subscriptions)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func resize() {
    let scale = size * (1 + level * 0.6)
    circle.transform = CGAffineTransform(scaleX: scale, y: scale)
  }

  private func tap() {
    switch voice.state {
    case .opening, .listening: voice.finish()
    case .recognizing: voice.canConfirm ? voice.confirm() : voice.cancel()
    case .failed(_, needsApp: true): openApp()
    default: voice.start(holding: false)
    }
    if voice.state == .idle { context.toolPanel = nil }
  }

  private func show(_ state: VoiceInput.State, willCancel: Bool, hasText: Bool) {
    // 说完了，字也已经在输入框里：回到按键，硅基流动的结果来了再换
    if state == .recognizing, hasText, AssistantSettings.streamsSpeech, !context.translator.isActive {
      if context.toolPanel == .voice { context.toolPanel = nil }
      return
    }
    var symbol = "mic.fill", color = UIColor.systemGray, label = "开始说话", size: CGFloat = 1
    problem.text = nil
    switch state {
    case .idle, .opening:
      // 不停在灰色上：淡蓝色小一圈，麦克风一开好就长到位
      color = .systemBlue.withAlphaComponent(0.4)
      size = 0.8
      if state == .opening { label = "正在打开麦克风" }
    case .listening:
      symbol = willCancel ? "xmark" : "mic.fill"
      color = willCancel ? .systemRed : .systemBlue
      label = willCancel ? "松开取消" : "说完了"
    case .recognizing:
      color = .clear
      label = "停止识别"
    case .failed(let message, let needsApp):
      // 没听到就是没听到，图标已经说明了
      problem.text = message == VoiceInput.unheard ? nil : message
      symbol = needsApp ? "gearshape.fill" : "arrow.clockwise"
      label = needsApp ? "打开 App 检查语音设置" : "重说一次"
    }
    circle.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .medium)), for: .normal)
    let grows = self.size < 1 && size == 1
    self.size = size
    UIView.animate(withDuration: grows ? 0.3 : 0, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
      self.circle.backgroundColor = color
      self.resize()
    }
    circle.accessibilityLabel = label
    circle.tintColor = state == .recognizing ? .systemBlue : .white
    if state == .recognizing { revising.show(on: circle, size: 76) } else { revising.hide() }
  }
}
