//
//  ButtonTableViewCell.swift
//  Hamster
//
//  Created by morse on 2023/6/14.
//

import HamsterKit
import HamsterUIKit
import OSLog
import ProgressHUD
import UIKit

public class ButtonTableViewCell: NibLessTableViewCell {
  static let identifier = "ButtonTableCell"

  // MARK: - properties

  override public var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.settingItemModel = self.settingItem
    return state
  }

  lazy var buttonView: UIButton = {
    let button = UIButton(type: .system)
    button.contentHorizontalAlignment = .leading
    button.titleLabel?.font = .preferredFont(forTextStyle: .body)
    button.titleLabel?.adjustsFontForContentSizeCategory = true
    button.addTarget(self, action: #selector(buttonHandled), for: .touchUpInside)
    button.addInteraction(UIContextMenuInteraction(delegate: self))
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }()

  private var settingItem: SettingItemModel

  // MARK: - initialization

  override public init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    self.settingItem = SettingItemModel()

    super.init(style: style, reuseIdentifier: reuseIdentifier)

    setupButtonView()
  }

  // MARK: - methods

  func updateWithSettingItem(_ item: SettingItemModel) {
    guard settingItem != item else { return }
    self.settingItem = item
    setNeedsUpdateConfiguration()
  }

  override public func updateConfiguration(using state: UICellConfigurationState) {
    super.updateConfiguration(using: state)

    buttonView.setTitle(state.settingItemModel?.text, for: .normal)
    // 没指定颜色时传 nil，跟随应用的主色
    buttonView.tintColor = state.settingItemModel?.textTintColor
  }

  func setupButtonView() {
    // 点按由按钮自己处理，行本身不变灰
    selectionStyle = .none
    contentView.addSubview(buttonView)
    keepStandardRowHeight()
    NSLayoutConstraint.activate([
      buttonView.topAnchor.constraint(equalTo: contentView.topAnchor),
      buttonView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      buttonView.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
      buttonView.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
    ])
  }

  @objc func buttonHandled() {
    Task {
      do {
        try await settingItem.buttonAction?()
      } catch {
        Logger.statistics.error("\(#file) error: \(error)")
        ProgressHUD.failed("操作异常：\(error.localizedDescription)", delay: 1.5)
      }
    }
  }
}

extension ButtonTableViewCell: UIContextMenuInteractionDelegate {
  public func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
    guard settingItem.type == .button else { return nil }
    guard let favoriteButton = settingItem.favoriteButton else { return nil }
    let isExists = UserDefaults.standard.favoriteButtonExist(button: favoriteButton)
    return UIContextMenuConfiguration(actionProvider: { [unowned self] _ in
      UIMenu(title: "", children: [isExists ? removeFavoriteAction(favoriteButton) : addFavoriteAction(favoriteButton)])
    })
  }

  func addFavoriteAction(_ favoriteButton: FavoriteButton) -> UIAction {
    return UIAction(
      title: "添加至首页",
      image: UIImage(systemName: "star.fill")?.withTintColor(.systemYellow),
      handler: { _ in
        UserDefaults.standard.setFavoriteButton(button: favoriteButton)
      })
  }

  func removeFavoriteAction(_ favoriteButton: FavoriteButton) -> UIAction {
    return UIAction(
      title: "取消添加",
      image: UIImage(systemName: "star.slash.fill")?.withTintColor(.systemYellow),
      handler: { _ in
        UserDefaults.standard.removeFavoriteButton(button: favoriteButton)
      })
  }
}
