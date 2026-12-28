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

  /// 打开 App
  private lazy var iconButton = makeButton(symbol: "gearshape", label: "设置") { [weak self] in
    self?.actionHandler.handle(.release, on: .url(URL(string: "\(HamsterConstants.appURL)/main"), id: "openHamster"))
  }

  private lazy var clipboardButton = makeButton(symbol: "doc.on.clipboard", label: "剪贴板") { [weak self] in self?.toggle(.clipboard) }
  private lazy var editButton = makeButton(symbol: "character.cursor.ibeam", label: "编辑") { [weak self] in self?.toggle(.edit) }
  private lazy var languageButton = makeButton(label: "中英切换") { [weak self] in self?.send(.switchChineseOrEnglish) }
  private lazy var scriptButton = makeButton(label: "简繁切换") { [weak self] in self?.send(.simplifiedTraditionalSwitch) }
  private lazy var translateButton = makeButton(symbol: "translate", fallback: "character.book.closed", label: "翻译") { [weak self] in self?.toggle(.translate) }
  private lazy var voiceButton = makeButton(symbol: "mic", label: "语音") { [weak self] in self?.toggleVoice() }

  /// 收起键盘
  private lazy var dismissKeyboardButton = makeButton(symbol: "chevron.down", label: "收起键盘") { [weak self] in
    self?.actionHandler.handle(.release, on: .dismissKeyboard)
  }

  private var buttons: [UIButton] {
    var buttons = [clipboardButton, editButton, languageButton, scriptButton, translateButton, voiceButton]
    if keyboardContext.displayAppIconButton { buttons.insert(iconButton, at: 0) }
    if keyboardContext.displayKeyboardDismissButton { buttons.append(dismissKeyboardButton) }
    return buttons
  }

  /// 常用功能栏
  private lazy var commonFunctionBar = UIStackView(.horizontal, spacing: 0, buttons)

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
    addSubview(commonFunctionBar)
  }

  override func activateViewConstraints() {
    NSLayoutConstraint.activate([
      commonFunctionBar.topAnchor.constraint(equalTo: topAnchor),
      commonFunctionBar.bottomAnchor.constraint(equalTo: bottomAnchor),
      commonFunctionBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      commonFunctionBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
    ])
  }

  override func setupAppearance() {
    self.style = appearance.candidateBarStyle
    updateButtons()
  }

  private func makeButton(symbol: String? = nil, fallback: String = "", label: String, action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    if let symbol = symbol {
      let configuration = UIImage.SymbolConfiguration(pointSize: 19)
      button.setImage(UIImage(systemName: symbol, withConfiguration: configuration) ?? UIImage(systemName: fallback, withConfiguration: configuration), for: .normal)
    }
    button.accessibilityLabel = label
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return button
  }

  /// 「中/英」这样的切换键：当前的一个用正常颜色，另一个变淡
  private func setSwitch(_ button: UIButton, _ first: String, _ second: String, isFirst: Bool) {
    let color = style.toolbarButtonFrontColor
    let dim = color.withAlphaComponent(0.35)
    let title = NSMutableAttributedString()
    title.append(NSAttributedString(string: first, attributes: [.font: UIFont.systemFont(ofSize: isFirst ? 18 : 13), .foregroundColor: isFirst ? color : dim]))
    title.append(NSAttributedString(string: "/", attributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: dim]))
    title.append(NSAttributedString(string: second, attributes: [.font: UIFont.systemFont(ofSize: isFirst ? 13 : 18), .foregroundColor: isFirst ? dim : color]))
    UIView.performWithoutAnimation {
      button.setAttributedTitle(title, for: .normal)
      button.layoutIfNeeded()
    }
    button.accessibilityValue = isFirst ? first : second
  }

  private func updateButtons() {
    let panel = keyboardContext.toolPanel
    let color = style.toolbarButtonFrontColor
    buttons.forEach { $0.tintColor = color }
    if panel == .clipboard { clipboardButton.tintColor = .systemBlue }
    if panel == .edit { editButton.tintColor = .systemBlue }
    if panel == .translate { translateButton.tintColor = .systemBlue }
    if panel == .voice { voiceButton.tintColor = .systemBlue }

    let key = keyboardContext.hamsterConfiguration?.rime?.keyValueOfSwitchSimplifiedAndTraditional ?? ""
    setSwitch(languageButton, "中", "英", isFirst: !rimeContext.asciiMode)
    setSwitch(scriptButton, "简", "繁", isFirst: !rimeContext.isTraditionalMode(key))
  }

  private func send(_ command: ShortcutCommand) {
    actionHandler.handle(.release, on: .shortCommand(command))
    updateButtons()
  }

  private func toggle(_ panel: ToolPanel) {
    if keyboardContext.toolPanel == .voice { keyboardContext.voiceInput.cancel() }
    keyboardContext.toolPanel = keyboardContext.toolPanel == panel ? nil : panel
  }

  private func toggleVoice() {
    let isOpen = keyboardContext.toolPanel == .voice
    toggle(.voice)
    if !isOpen { keyboardContext.voiceInput.start(holding: false) }
  }

  func combine() {
    // 面板开关、方案选项变化时更新按钮
    keyboardContext.$toolPanel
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
