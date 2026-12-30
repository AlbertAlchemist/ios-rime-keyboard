//
//  KeyboardLayoutRootView.swift
//
//
//  Created by morse on 2023/9/13.
//

import Combine
import HamsterKeyboardKit
import HamsterUIKit
import UIKit

class KeyboardLayoutRootView: NibLessView {
  private let keyboardSettingsViewModel: KeyboardSettingsViewModel
  private var subscriptions = Set<AnyCancellable>()

  private lazy var listView: UICollectionView = {
    let layout = UICollectionViewCompositionalLayout { _, layoutEnvironment in
      var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
      configuration.trailingSwipeActionsConfigurationProvider = { [unowned self] indexPath in
        let item = diffableDataSource.snapshot(for: indexPath.section).items[indexPath.item]
        guard item.keyboardType.isCustom else { return nil }

        let action = UIContextualAction(style: .destructive, title: "删除", handler: { [unowned self] _, _, completion in
          confirm("删除这个布局？", message: "不能恢复。", action: "删除") { [unowned self] in
            keyboardSettingsViewModel.deleteCustomizeKeyboardLayout(item.keyboardType)
          }
          completion(false)
        })
        return UISwipeActionsConfiguration(actions: [action])
      }

      let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: layoutEnvironment)
      return section
    }

    let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
    view.delegate = self
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private lazy var diffableDataSource: UICollectionViewDiffableDataSource<Int, KeyboardSettingsViewModel.KeyboardLayoutItem> = {
    let dataSource = makeDataSource()
    return dataSource
  }()

  init(keyboardSettingsViewModel: KeyboardSettingsViewModel) {
    self.keyboardSettingsViewModel = keyboardSettingsViewModel

    super.init(frame: .zero)

    addSubview(listView)
    listView.fillSuperview()

    keyboardSettingsViewModel.reloadRootViewPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] _ in
        loadDataSource()
      }
      .store(in: &subscriptions)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()

    if let _ = window {
      loadDataSource()
    }
  }
}

extension KeyboardLayoutRootView {
  func loadDataSource() {
    self.diffableDataSource.apply(keyboardSettingsViewModel.initKeyboardLayoutDataSource(), animatingDifferences: false)
  }

  func cellRegistration() -> UICollectionView.CellRegistration<UICollectionViewListCell, KeyboardSettingsViewModel.KeyboardLayoutItem> {
    UICollectionView.CellRegistration { cell, _, item in
      var configuration = cell.defaultContentConfiguration()
      configuration.text = item.keyboardType.label
      cell.contentConfiguration = configuration

      // 没选中时也占着位置，文字才对得齐
      let checkmark = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)))
      checkmark.alpha = item.checkState ? 1 : 0
      checkmark.isAccessibilityElement = item.checkState
      checkmark.accessibilityLabel = "已选中"
      var accessories: [UICellAccessory] = [
        .customView(configuration: .init(customView: checkmark, placement: .leading(displayed: .always))),
      ]

      // 自定义布局写在配置文件里，没有设置页
      if !item.keyboardType.isCustom {
        let button = UIButton(type: .detailDisclosure)
        button.accessibilityLabel = "设置\(item.keyboardType.label)"
        button.addAction(UIAction { _ in item.settings() }, for: .touchUpInside)
        accessories.append(.customView(configuration: .init(customView: button, placement: .trailing(displayed: .always))))
      }
      cell.accessories = accessories
    }
  }

  func makeDataSource() -> UICollectionViewDiffableDataSource<Int, KeyboardSettingsViewModel.KeyboardLayoutItem> {
    let cellRegistration = cellRegistration()

    return UICollectionViewDiffableDataSource<Int, KeyboardSettingsViewModel.KeyboardLayoutItem>(
      collectionView: listView,
      cellProvider: { collectionView, indexPath, item in
        collectionView.dequeueConfiguredReusableCell(
          using: cellRegistration,
          for: indexPath,
          item: item
        )
      }
    )
  }
}

extension KeyboardLayoutRootView: UICollectionViewDelegate {
  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    collectionView.deselectItem(at: indexPath, animated: true)
    diffableDataSource.itemIdentifier(for: indexPath)?.setChecked()
  }
}
