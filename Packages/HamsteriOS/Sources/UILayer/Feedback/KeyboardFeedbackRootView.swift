//
//  KeyboardFeedbackRootView.swift
//
//
//  Created by morse on 14/7/2023.
//

import Combine
import HamsterUIKit
import UIKit

class KeyboardFeedbackRootView: NibLessView {
  // MARK: properties

  private var subscriptions = Set<AnyCancellable>()
  private let keyboardFeedbackViewModel: KeyboardFeedbackViewModel

  /// 震动强度，只在打开震动时有这一行
  private let intensityIndexPath = IndexPath(row: 1, section: 1)

  lazy var tableView: UITableView = {
    let tableView = UITableView(frame: .zero, style: .insetGrouped)
    tableView.register(ToggleTableViewCell.self, forCellReuseIdentifier: ToggleTableViewCell.identifier)
    tableView.register(PullDownMenuCell.self, forCellReuseIdentifier: PullDownMenuCell.identifier)
    tableView.delegate = self
    tableView.dataSource = self
    tableView.allowsSelection = false
    return tableView
  }()

  // MARK: methods

  init(frame: CGRect = .zero, keyboardFeedbackViewModel: KeyboardFeedbackViewModel) {
    self.keyboardFeedbackViewModel = keyboardFeedbackViewModel

    super.init(frame: frame)

    setupTableView()

    keyboardFeedbackViewModel.hapticFeedbackStatePublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] _ in
        updateIntensityRow()
      }
      .store(in: &subscriptions)
  }

  func setupTableView() {
    addSubview(tableView)
    tableView.fillSuperview()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()

    if let _ = window {
      tableView.reloadData()
    }
  }

  private func updateIntensityRow() {
    let isShown = tableView.numberOfRows(inSection: intensityIndexPath.section) > intensityIndexPath.row
    let isEnabled = keyboardFeedbackViewModel.enableHapticFeedback
    if isEnabled, isShown {
      tableView.reloadRows(at: [intensityIndexPath], with: .none)
    } else if isEnabled {
      tableView.insertRows(at: [intensityIndexPath], with: .fade)
    } else if isShown {
      tableView.deleteRows(at: [intensityIndexPath], with: .fade)
    }
  }
}

extension KeyboardFeedbackRootView: UITableViewDataSource, UITableViewDelegate {
  func numberOfSections(in tableView: UITableView) -> Int {
    2
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == intensityIndexPath.section && keyboardFeedbackViewModel.enableHapticFeedback ? 2 : 1
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    if indexPath == intensityIndexPath {
      let cell = tableView.dequeueReusableCell(withIdentifier: PullDownMenuCell.identifier, for: indexPath)
      guard let cell = cell as? PullDownMenuCell else { return cell }
      cell.updateWithSettingItem(keyboardFeedbackViewModel.intensitySetting)
      return cell
    }

    let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableViewCell.identifier, for: indexPath)
    guard let cell = cell as? ToggleTableViewCell else { return cell }
    cell.updateWithSettingItem(indexPath.section == 0 ? keyboardFeedbackViewModel.soundSetting : keyboardFeedbackViewModel.hapticSetting)
    return cell
  }

  func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
    // 应用读不到键盘有没有完全访问，所以一直留着这一句
    section == 1 ? "震动需要给键盘打开「允许完全访问」。" : nil
  }
}
