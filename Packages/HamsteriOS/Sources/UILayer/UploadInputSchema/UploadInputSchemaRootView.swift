//
//  UploadInputSchemaRootView.swift
//
//
//  Created by morse on 2023/7/11.
//

import Combine
import HamsterKit
import HamsterUIKit
import ProgressHUD
import UIKit

class UploadInputSchemaRootView: NibLessView {
  // MARK: properties

  private let viewModel: UploadInputSchemaViewModel
  private var subscriptions = Set<AnyCancellable>()

  private lazy var tableView: UITableView = {
    let tableView = UITableView(frame: .zero, style: .insetGrouped)
    tableView.register(ToggleTableViewCell.self, forCellReuseIdentifier: ToggleTableViewCell.identifier)
    tableView.dataSource = self
    tableView.delegate = self
    return tableView
  }()

  private lazy var serverSetting: SettingItemModel = .init(
    text: "Wi‑Fi 传文件",
    type: .toggle,
    toggleValue: { [unowned self] in viewModel.fileServerRunning },
    toggleHandled: { [unowned self] in
      guard $0 != viewModel.fileServerRunning else { return }
      viewModel.managerfileServer()
    }
  )

  // MARK: methods

  init(frame: CGRect = .zero, uploadInputSchemaViewModel: UploadInputSchemaViewModel) {
    self.viewModel = uploadInputSchemaViewModel

    super.init(frame: frame)

    constructViewHierarchy()
    activateViewConstraints()

    self.viewModel.$fileServerRunning
      .receive(on: DispatchQueue.main)
      .removeDuplicates()
      .sink { [unowned self] _ in
        // 离开页面时服务会自己停，开关跟着变
        (tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? ToggleTableViewCell)?.updateWithSettingItem(serverSetting)
      }
      .store(in: &subscriptions)
  }

  override func constructViewHierarchy() {
    addSubview(tableView)
  }

  override func activateViewConstraints() {
    tableView.fillSuperview()
  }

  func localIPCell() -> UITableViewCell {
    var valueCellConfig = UIListContentConfiguration.valueCell()
    valueCellConfig.text = "地址"
    if let ip = UIDevice.current.getAddress() {
      valueCellConfig.secondaryText = "http://\(ip)"
    } else {
      valueCellConfig.secondaryText = "没有连上 Wi‑Fi"
    }

    let cell = UITableViewCell()
    cell.contentConfiguration = valueCellConfig
    return cell
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()

    if let _ = window {
      tableView.reloadData()
    }
  }
}

extension UploadInputSchemaRootView: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    2
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    if indexPath.row == 1 {
      return localIPCell()
    }
    let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableViewCell.identifier, for: indexPath)
    guard let cell = cell as? ToggleTableViewCell else { return cell }
    cell.selectionStyle = .none
    cell.updateWithSettingItem(serverSetting)
    return cell
  }

  func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
    "开着时，同一网络里的人都能读写这些文件。"
  }
}

extension UploadInputSchemaRootView: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    if indexPath.row == 1 {
      if let ip = UIDevice.current.getAddress() {
        UIPasteboard.general.string = "http://\(ip)"
        ProgressHUD.success("已复制", delay: 1.5)
      }
    }
    tableView.deselectRow(at: indexPath, animated: true)
  }
}
