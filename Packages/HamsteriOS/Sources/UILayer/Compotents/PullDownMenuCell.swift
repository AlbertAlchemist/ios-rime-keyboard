//
//  PullDownMenuCell.swift
//
//
//  Created by morse on 2023/10/18.
//

import HamsterUIKit
import UIKit

/// 下拉选择按钮
public class PullDownMenuCell: NibLessTableViewCell {
  static let identifier = "PullDownMenuCell"

  var settingItem: SettingItemModel?

  override public var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.settingItemModel = self.settingItem
    return state
  }

  lazy var titleLabel: UILabel = {
    let label = UILabel(frame: .zero)
    label.font = .preferredFont(forTextStyle: .body)
    label.adjustsFontForContentSizeCategory = true
    label.translatesAutoresizingMaskIntoConstraints = false
    label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    return label
  }()

  lazy var valueButton: UIButton = {
    var configuration = UIButton.Configuration.plain()
    configuration.baseForegroundColor = .secondaryLabel
    configuration.image = UIImage(systemName: "chevron.up.chevron.down")
    configuration.imagePlacement = .trailing
    configuration.imagePadding = 4
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
    configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 0)
    configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var outgoing = incoming
      outgoing.font = UIFont.preferredFont(forTextStyle: .body)
      return outgoing
    }

    let valueButton = UIButton(configuration: configuration)
    valueButton.contentHorizontalAlignment = .trailing
    valueButton.showsMenuAsPrimaryAction = true
    valueButton.translatesAutoresizingMaskIntoConstraints = false
    valueButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    return valueButton
  }()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)

    setupContentView()
  }

  func setupContentView() {
    contentView.addSubview(titleLabel)
    contentView.addSubview(valueButton)
    keepStandardRowHeight()

    let margins = contentView.layoutMarginsGuide
    NSLayoutConstraint.activate([
      titleLabel.topAnchor.constraint(equalTo: margins.topAnchor),
      titleLabel.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
      titleLabel.leadingAnchor.constraint(equalTo: margins.leadingAnchor),

      valueButton.topAnchor.constraint(equalTo: contentView.topAnchor),
      valueButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      valueButton.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      valueButton.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
    ])
  }

  func updateWithSettingItem(_ item: SettingItemModel) {
    self.settingItem = item
    setNeedsUpdateConfiguration()
  }

  override public func updateConfiguration(using state: UICellConfigurationState) {
    super.updateConfiguration(using: state)

    titleLabel.text = state.settingItemModel?.text
    valueButton.configuration?.title = state.settingItemModel?.textValue?()
    if let actions = state.settingItemModel?.pullDownMenuActionsBuilder?() {
      valueButton.menu = UIMenu(title: "", children: actions)
    }
  }
}
