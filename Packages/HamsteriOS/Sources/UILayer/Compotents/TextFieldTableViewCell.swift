//
//  TextFieldTableViewCell.swift
//  Hamster
//
//  Created by morse on 2023/6/14.
//

import HamsterUIKit
import UIKit

class CellTextField: UITextField {
  /// 左边有图标时，文字和它隔开一点
  private func spaced(_ rect: CGRect) -> CGRect {
    guard leftView != nil else { return rect }
    return rect.inset(by: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 0))
  }

  override func textRect(forBounds bounds: CGRect) -> CGRect {
    spaced(super.textRect(forBounds: bounds))
  }

  override func editingRect(forBounds bounds: CGRect) -> CGRect {
    spaced(super.editingRect(forBounds: bounds))
  }
}

class TextFieldTableViewCell: NibLessTableViewCell, UITextFieldDelegate {
  static let identifier = "TextFieldTableViewCell"

  // MARK: - properties

  override var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.settingItemModel = self.settingItem
    return state
  }

  private var settingItem: SettingItemModel? = nil

  public lazy var textField: UITextField = {
    let textField = CellTextField(frame: .zero)
    textField.font = .preferredFont(forTextStyle: .body)
    textField.adjustsFontForContentSizeCategory = true
    textField.leftViewMode = .always
    textField.clearButtonMode = .whileEditing
    textField.delegate = self
    textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return textField
  }()

  private lazy var leftTextLabel: UILabel = {
    let label = UILabel(frame: .zero)
    label.font = .preferredFont(forTextStyle: .body)
    label.adjustsFontForContentSizeCategory = true
    label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    return label
  }()

  private lazy var rowView: UIStackView = {
    let stackView = UIStackView(arrangedSubviews: [leftTextLabel, textField])
    stackView.axis = .horizontal
    stackView.alignment = .fill
    stackView.spacing = 12
    return stackView
  }()

  // MARK: - Initialization

  override init(style: UITableViewCell.CellStyle = .default, reuseIdentifier: String? = TextFieldTableViewCell.identifier) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)

    setupTextFieldView()
  }

  // MARK: - methods

  override func prepareForReuse() {
    super.prepareForReuse()
    textField.leftView = nil
    textField.text = nil
  }

  override func updateConfiguration(using state: UICellConfigurationState) {
    super.updateConfiguration(using: state)

    if let iconImage = state.settingItemModel?.icon {
      let imageView = UIImageView(image: iconImage)
      imageView.contentMode = .scaleAspectFit
      imageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(textFieldFocus)))
      textField.leftView = imageView
    }
    let title = state.settingItemModel?.text ?? ""
    leftTextLabel.text = title
    leftTextLabel.isHidden = title.isEmpty
    // 左边有名称时，值靠右，和系统设置一样
    textField.textAlignment = title.isEmpty ? .natural : .right
    // 正在输入时不动里面的字
    if !textField.isEditing {
      textField.text = state.settingItemModel?.textValue?()
    }
    textField.placeholder = state.settingItemModel?.placeholder
  }

  func updateWithSettingItem(_ item: SettingItemModel) {
    self.settingItem = item
    setNeedsUpdateConfiguration()
  }

  func setupTextFieldView() {
    contentView.addSubview(rowView)
    rowView.fillSuperviewOnMarginsGuide()
    keepStandardRowHeight()
  }

  @objc func textFieldFocus() {
    textField.becomeFirstResponder()
  }

  // MARK: implementation UITextFieldDelegate

  func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
    settingItem?.textFieldShouldBeginEditing ?? true
  }

  func textFieldDidEndEditing(_ textField: UITextField) {
    settingItem?.textHandled?(textField.text ?? "")
  }

  func textFieldShouldEndEditing(_ textField: UITextField) -> Bool {
    return true
  }

  // 当按下 "return" 键时调用。
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    textField.resignFirstResponder()
    return true
  }
}
