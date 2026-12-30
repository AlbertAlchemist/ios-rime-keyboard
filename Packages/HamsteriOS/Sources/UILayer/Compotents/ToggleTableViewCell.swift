//
//  ToggleTableViewCell.swift
//  Hamster
//
//  Created by morse on 2023/6/14.
//

import HamsterUIKit
import UIKit

class ToggleTableViewCell: NibLessTableViewCell {
  static let identifier = "ToggleTableViewCell"

  // MARK: - properties

  override var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.settingItemModel = self.settingItem
    return state
  }

  lazy var label: UILabel = {
    let label = UILabel(frame: .zero)
    label.font = .preferredFont(forTextStyle: .body)
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 0
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
  }()

  lazy var switchView: UISwitch = {
    let switchView = UISwitch(frame: .zero)
    switchView.addTarget(self, action: #selector(toggleAction), for: .valueChanged)
    switchView.translatesAutoresizingMaskIntoConstraints = false
    switchView.setContentHuggingPriority(.required, for: .horizontal)
    switchView.setContentCompressionResistancePriority(.required, for: .horizontal)
    return switchView
  }()

  public var settingItem: SettingItemModel? = nil

  // MARK: - initialization

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    contentView.addSubview(label)
    contentView.addSubview(switchView)
    keepStandardRowHeight()

    let margins = contentView.layoutMarginsGuide
    NSLayoutConstraint.activate([
      label.topAnchor.constraint(equalTo: margins.topAnchor),
      label.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
      label.leadingAnchor.constraint(equalTo: margins.leadingAnchor),

      switchView.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
      switchView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
      switchView.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
    ])
  }

  // MARK: - methods

  override func prepareForReuse() {
    super.prepareForReuse()
    label.text = ""
  }

  func updateWithSettingItem(_ item: SettingItemModel) {
    // guard settingItem != item else { return }
    self.settingItem = item
    setNeedsUpdateConfiguration()
  }

  @objc func toggleAction(_ sender: UISwitch) {
    settingItem?.toggleHandled?(sender.isOn)
  }

  override func updateConfiguration(using state: UICellConfigurationState) {
    super.updateConfiguration(using: state)
    guard state.settingItemModel != nil else { return }

    label.text = state.settingItemModel?.text
    if let toggleValue = state.settingItemModel?.toggleValue {
      let value = toggleValue()
      switchView.setOn(value, animated: false)
    }
  }
}
