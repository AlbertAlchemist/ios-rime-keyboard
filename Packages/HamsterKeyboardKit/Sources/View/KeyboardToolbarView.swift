//
//  KeyboardToolbarView.swift
//
//
//  Created by morse on 2023/8/19.
//

import Combine
import HamsterKit
import HamsterUIKit
import UIKit

/**
 键盘工具栏

 用于显示：
 1. 候选文字，包含横向部分文字显示及下拉显示全部文字
 2. 常用功能视图
 */
class KeyboardToolbarView: NibLessView {
  private let appearance: KeyboardAppearance
  private let actionHandler: KeyboardActionHandler
  private let keyboardContext: KeyboardContext
  private var rimeContext: RimeContext
  private var style: CandidateBarStyle
  private var userInterfaceStyle: UIUserInterfaceStyle
  private var oldBounds: CGRect = .zero
  private var subscriptions = Set<AnyCancellable>()

  // MARK: - 常用功能按钮

  private var iconSize: CGFloat { CGFloat(KeyboardStyle.current.toolbarIconSize ?? 15) }
  /// 每个按钮占的宽度，放不下时一起变窄
  private static let buttonWidth: CGFloat = 45

  /// 没有直接显示的功能收在「更多」里
  private lazy var moreButton = makeButton(symbol: "square.grid.2x2", label: "更多") { [weak self] in self?.toggle(.more) }

  /// 直接显示的功能，在 App 的「工具栏」里选择
  private var items: [KeyboardTool] = []
  private var itemButtons: [KeyboardTool: UIButton] = [:]

  /// 设置变了才重新排列
  private func reloadItems() {
    let new = AssistantSettings.toolbarItems
    guard new != items || commonFunctionBar.arrangedSubviews.isEmpty else { return }
    items = new
    commonFunctionBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
    itemButtons = [:]
    for item in new {
      itemButtons[item] = makeButton(symbol: item == .language || item == .script ? nil : item.symbol, label: item.title) { [weak self] in self?.perform(item) }
    }
    let more = KeyboardTool.hidden(from: new).isEmpty ? [] : [moreButton]
    (more + new.compactMap { itemButtons[$0] }).forEach(commonFunctionBar.addArrangedSubview)
    updateButtons()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { reloadItems() }
  }

  /// 执行一个功能，工具栏和「更多」共用
  func perform(_ item: KeyboardTool) {
    switch item {
    case .emoji:
      keyboardContext.toolPanel = nil
      actionHandler.handle(.release, on: keyboardContext.keyboardType == .emojis ? .returnLastKeyboard : .keyboardType(.emojis))
    case .clipboard: toggle(.clipboard)
    case .edit: toggle(.edit)
    case .translate:
      keyboardContext.toolPanel = nil
      let translator = keyboardContext.translator
      translator.isActive ? translator.finish() : translator.start()
    case .voice: toggleVoice()
    case .language: send(.switchChineseOrEnglish)
    case .script: send(.simplifiedTraditionalSwitch)
    case .apple:
      AssistantSettings.usesAppleJudge.toggle()
      rimeContext.calibrator.prepare()
      updateButtons()
    case .settings: actionHandler.handle(.release, on: .url(URL(string: "\(HamsterConstants.appURL)/main"), id: "openHamster"))
    case .dismiss:
      keyboardContext.toolPanel = nil
      actionHandler.handle(.release, on: .dismissKeyboard)
    }
  }

  /// 不透明的底板。键盘底色近乎透明，系统又在后面垫了玻璃，没有它，App 里的内容会透到候选词后面
  private let plate = UIView()

  /// 常用功能栏
  private lazy var commonFunctionBar = UIStackView(.horizontal, spacing: 0, [])

  /// 候选文字视图
  lazy var candidateBarView: CandidateBarView = {
    let view = CandidateBarView(
      style: style,
      actionHandler: actionHandler,
      keyboardContext: keyboardContext,
      rimeContext: rimeContext
    )
    return view
  }()

  init(appearance: KeyboardAppearance, actionHandler: KeyboardActionHandler, keyboardContext: KeyboardContext, rimeContext: RimeContext) {
    self.appearance = appearance
    self.actionHandler = actionHandler
    self.keyboardContext = keyboardContext
    self.rimeContext = rimeContext
    // KeyboardToolbarView 为 candidateBarStyle 样式根节点, 这里生成一次，减少计算次数
    self.style = appearance.candidateBarStyle
    self.userInterfaceStyle = keyboardContext.colorScheme

    super.init(frame: .zero)

    setupSubview()
    reloadItems()

    combine()
  }

  func setupSubview() {
    constructViewHierarchy()
    activateViewConstraints()
    setupAppearance()
  }

  override func layoutSubviews() {
    super.layoutSubviews()

    if userInterfaceStyle != keyboardContext.colorScheme {
      userInterfaceStyle = keyboardContext.colorScheme
      setupAppearance()
      candidateBarView.setStyle(self.style)
    }
  }

  override func constructViewHierarchy() {
    plate.translatesAutoresizingMaskIntoConstraints = false
    plate.isUserInteractionEnabled = false
    plate.layer.cornerRadius = KeyboardStyle.current.radius
    plate.layer.cornerCurve = .continuous
    addSubview(plate)
    addSubview(commonFunctionBar)
  }

  override func activateViewConstraints() {
    NSLayoutConstraint.activate([
      plate.topAnchor.constraint(equalTo: topAnchor, constant: 2),
      plate.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
      plate.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
      plate.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
      commonFunctionBar.topAnchor.constraint(equalTo: topAnchor),
      commonFunctionBar.bottomAnchor.constraint(equalTo: bottomAnchor),
      // 靠右排，左边空着
      commonFunctionBar.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
      commonFunctionBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
    ])
  }

  override func setupAppearance() {
    self.style = appearance.candidateBarStyle
    // 配色自带不透明底色时就不用底板
    plate.isHidden = (appearance.backgroundStyle.backgroundColor?.cgColor.alpha ?? 0) > 0.9 && Skin.current?.background?.image == nil && Skin.current?.color(\.plate, dark: keyboardContext.colorScheme == .dark) == nil
    plate.backgroundColor = .keyboardPlate(dark: keyboardContext.colorScheme == .dark)
    updateButtons()
  }

  private func makeButton(symbol: String? = nil, fallback: String = "", label: String, action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    if let symbol = symbol {
      // 这两个图标本身偏高，收一点才和别的一样大
      let isTall = [KeyboardTool.clipboard.symbol, KeyboardTool.edit.symbol].contains(symbol)
      let configuration = UIImage.SymbolConfiguration(pointSize: isTall ? iconSize * 0.87 : iconSize, weight: .light)
      // 笑脸在深色下会自动变成实心，和别的不搭
      if symbol == KeyboardTool.emoji.symbol { button.overrideUserInterfaceStyle = .light }
      button.setImage(UIImage(systemName: symbol, withConfiguration: configuration) ?? UIImage(systemName: fallback, withConfiguration: configuration), for: .normal)
    }
    let width = button.widthAnchor.constraint(equalToConstant: Self.buttonWidth)
    width.priority = .defaultHigh
    width.isActive = true
    button.accessibilityLabel = label
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return button
  }

  private func updateButtons() {
    let panel = keyboardContext.toolPanel
    let color = style.toolbarButtonFrontColor.withAlphaComponent(0.75)
    moreButton.tintColor = color
    itemButtons.values.forEach { $0.tintColor = color }
    if let panel = panel {
      let item: KeyboardTool?
      switch panel {
      case .more: item = nil
      case .clipboard: item = .clipboard
      case .edit: item = .edit
      case .voice: item = .voice
      }
      (item.flatMap { itemButtons[$0] } ?? moreButton).tintColor = .systemBlue
    }

    let voice = keyboardContext.voiceInput
    if voice.state == .recognizing, voice.canConfirm { itemButtons[.voice]?.tintColor = .systemBlue }
    if AssistantSettings.usesAppleJudge { itemButtons[.apple]?.tintColor = .systemBlue }
    if keyboardContext.translator.isActive { itemButtons[.translate]?.tintColor = .systemBlue }

    // 只显示当前的一个字
    let key = keyboardContext.hamsterConfiguration?.rime?.keyValueOfSwitchSimplifiedAndTraditional ?? ""
    show(rimeContext.asciiMode ? "英" : "中", on: itemButtons[.language], color: color)
    show(rimeContext.isTraditionalMode(key) ? "繁" : "简", on: itemButtons[.script], color: color)
  }

  private func show(_ text: String, on button: UIButton?, color: UIColor) {
    guard let button = button else { return }
    UIView.performWithoutAnimation {
      button.setAttributedTitle(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: iconSize), .foregroundColor: color]), for: .normal)
      button.layoutIfNeeded()
    }
    button.accessibilityValue = text
  }

  private func send(_ command: ShortcutCommand) {
    actionHandler.handle(.release, on: .shortCommand(command))
    updateButtons()
  }

  private func toggle(_ panel: ToolPanel) {
    keyboardContext.voiceInput.confirm()
    if keyboardContext.toolPanel == .voice { keyboardContext.voiceInput.cancel() }
    keyboardContext.toolPanel = keyboardContext.toolPanel == panel ? nil : panel
  }

  /// 说完了，字还在修改：麦克风变成白圈，点一下就停。工具栏上没放麦克风的，临时放一个
  private let revising = RevisingMark()
  private lazy var temporaryVoiceButton = makeButton(symbol: KeyboardTool.voice.symbol, label: KeyboardTool.voice.title) { [weak self] in self?.toggleVoice() }

  private func showRevising(_ isRevising: Bool) {
    let button = itemButtons[.voice] ?? temporaryVoiceButton
    guard isRevising else {
      revising.hide()
      temporaryVoiceButton.removeFromSuperview()
      return updateButtons()
    }
    if button === temporaryVoiceButton, button.superview == nil { commonFunctionBar.addArrangedSubview(button) }
    revising.show(on: button, size: 30)
    button.tintColor = .systemBlue
  }

  private func toggleVoice() {
    // 正在修改时点它：就用现在的字
    if keyboardContext.voiceInput.state == .recognizing, keyboardContext.toolPanel != .voice { return keyboardContext.voiceInput.confirm() }
    let isOpen = keyboardContext.toolPanel == .voice
    toggle(.voice)
    if !isOpen { keyboardContext.voiceInput.start(holding: false) }
  }

  /// 手写的结果，盖在候选栏上
  private lazy var handwritingBar = HandwritingBar(handwriting: keyboardContext.handwriting)

  func combine() {
    keyboardContext.handwriting.$bar
      .sink { [weak self] content in
        guard let self = self, content != nil || self.handwritingBar.superview != nil else { return }
        if self.handwritingBar.superview == nil { self.pin(self.handwritingBar) }
        self.handwritingBar.show(content)
        self.handwritingBar.backgroundColor = .keyboardPlate(dark: self.keyboardContext.colorScheme == .dark, opaque: true)
        self.bringSubviewToFront(self.handwritingBar)
      }
      .store(in: &subscriptions)
    keyboardContext.voiceInput.$state.combineLatest(keyboardContext.voiceInput.$canConfirm, keyboardContext.$toolPanel)
      .map { $0 == .recognizing && $1 && $2 != .voice }
      .removeDuplicates()
      .dropFirst()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.showRevising($0) }
      .store(in: &subscriptions)
    // 面板开关、方案选项变化时更新按钮
    keyboardContext.$toolPanel
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.updateButtons() }
      .store(in: &subscriptions)
    keyboardContext.translator.$isActive
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.updateButtons() }
      .store(in: &subscriptions)
    rimeContext.$optionState
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.updateButtons() }
      .store(in: &subscriptions)

    rimeContext.userInputKeyPublished
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in
        guard let self = self else { return }
        // 联想时没有编码但有候选词，也要显示候选栏
        let isEmpty = $0.isEmpty && self.rimeContext.suggestions.isEmpty
        if isEmpty, self.commonFunctionBar.isHidden { self.updateButtons() }
        self.commonFunctionBar.isHidden = !isEmpty
        self.candidateBarView.isHidden = isEmpty

        if self.candidateBarView.superview == nil {
          candidateBarView.setStyle(self.style)
          addSubview(candidateBarView)
          candidateBarView.fillSuperview()
        }

        // 检测是否启用内嵌编码
        guard !keyboardContext.enableEmbeddedInputMode else { return }
        if self.keyboardContext.keyboardType.isChineseNineGrid {
          // Debug
          // self.phoneticArea.text = inputKeys + " | " + self.rimeContext.t9UserInputKey
          candidateBarView.phoneticLabel.text = self.rimeContext.t9UserInputKey
        } else {
          candidateBarView.phoneticLabel.text = $0
        }
      }
      .store(in: &subscriptions)
  }
}
