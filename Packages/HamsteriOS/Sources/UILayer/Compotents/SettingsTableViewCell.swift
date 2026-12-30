//
//  SettingCellTableViewCell.swift
//  Hamster
//
//  Created by morse on 2023/6/12.
//

import HamsterUIKit
import UIKit

extension UITableViewCell {
  /// 自己排版的行至少 44 点高，字号调大时再往上长
  func keepStandardRowHeight() {
    let height = contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
    height.priority = UILayoutPriority(999)
    height.isActive = true
  }
}

public class SettingTableViewCell: NibLessTableViewCell {
  static let identifier = "SettingTableViewCell"

  private var setting: SettingItemModel?

  override public var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.settingItemModel = self.setting
    return state
  }

  override public init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
  }

  /// 同一项也要重新取一遍：右边的值可能在子页面里改过
  func updateWithSettingItem(_ item: SettingItemModel) {
    self.setting = item
    setNeedsUpdateConfiguration()
  }

  override public func updateConfiguration(using state: UICellConfigurationState) {
    super.updateConfiguration(using: state)

    var config = UIListContentConfiguration.valueCell()
    config.text = state.settingItemModel?.text
    config.textProperties.font = .preferredFont(forTextStyle: .body)
    config.textProperties.adjustsFontForContentSizeCategory = true
    if state.settingItemModel?.type == .navigation {
      config.secondaryText = state.settingItemModel?.navigationLinkLabel()
    } else {
      config.secondaryText = state.settingItemModel?.secondaryText
    }
    config.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
    config.secondaryTextProperties.adjustsFontForContentSizeCategory = true
    config.secondaryTextProperties.color = .secondaryLabel
    if let icon = state.settingItemModel?.icon {
      config.image = icon
      config.imageProperties.reservedLayoutSize = CGSize(width: 29, height: 29)
      config.imageToTextPadding = 16
    }
    if let type = state.settingItemModel?.accessoryType {
      accessoryType = type
    }
    contentConfiguration = config
  }
}
