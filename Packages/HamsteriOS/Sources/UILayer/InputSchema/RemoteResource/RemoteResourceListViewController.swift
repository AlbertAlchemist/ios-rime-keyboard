//
//  RemoteResourceListViewController.swift
//  HamsteriOS
//
//  Created by morse on 2026/12/1.
//

import Combine
import HamsterKit
import HamsterUIKit
import UIKit

/// 远程方案下载（万象 Pure / GPL 雾凇拼音等）与远程语法模型下载列表页
class RemoteResourceListViewController: NibLessViewController {
  private static let cellIdentifier = "RemoteResourceTableViewCell"

  private let kind: RemoteResourceKind
  private let inputSchemaViewModel: InputSchemaViewModel
  private let store: RemoteResourceStore
  private var items: [RemoteResourceItem] = []
  private var downloadSubscription: AnyCancellable?
  private weak var downloadProgressAlert: UIAlertController?

  private lazy var emptyLabel: UILabel = {
    let label = UILabel(frame: .zero)
    label.font = .preferredFont(forTextStyle: .body)
    label.textAlignment = .center
    label.textColor = .secondaryLabel
    label.text = "还没有下载源"
    return label
  }()

  private lazy var tableView: UITableView = {
    let tableView = UITableView(frame: .zero, style: .insetGrouped)
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellIdentifier)
    tableView.delegate = self
    tableView.dataSource = self
    tableView.backgroundView = emptyLabel
    return tableView
  }()

  init(
    kind: RemoteResourceKind,
    inputSchemaViewModel: InputSchemaViewModel,
    store: RemoteResourceStore = .shared
  ) {
    self.kind = kind
    self.inputSchemaViewModel = inputSchemaViewModel
    self.store = store
    super.init()
  }

  override func loadView() {
    let container = UIView(frame: .zero)
    container.backgroundColor = .systemGroupedBackground
    container.addSubview(tableView)
    tableView.fillSuperview()
    view = container
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    switch kind {
    case .inputSchema:
      title = "下载方案"
    case .grammarModel:
      title = "下载语法模型"
    }

    let addButton = UIBarButtonItem(
      barButtonSystemItem: .add,
      target: self,
      action: #selector(addResourceTapped)
    )
    navigationItem.rightBarButtonItem = addButton
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    reloadItems()
    observeRemoteDownloadState()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    downloadSubscription?.cancel()
    downloadSubscription = nil
  }

  private func observeRemoteDownloadState() {
    downloadSubscription = inputSchemaViewModel.remoteDownloadStatePublisher
      .receive(on: DispatchQueue.main)
      .sink { [weak self] state in
        self?.handleDownloadState(state)
      }
  }

  private func handleDownloadState(_ state: RemoteDownloadState) {
    switch state {
    case .downloading(let name, let progress, let bytesWritten, let bytesExpected):
      let message = Self.formatDownloadProgress(
        progress: progress,
        bytesWritten: bytesWritten,
        bytesExpected: bytesExpected
      )
      if let alert = downloadProgressAlert {
        alert.title = "正在下载 \(name)"
        alert.message = message
      } else if presentedViewController == nil {
        presentDownloadProgressAlert(name: name, message: message)
      } else if let coordinator = presentedViewController?.transitionCoordinator {
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
          guard let self, self.downloadProgressAlert == nil, self.presentedViewController == nil else { return }
          if case .downloading(let latestName, let latestProgress, let latestWritten, let latestExpected) =
            self.inputSchemaViewModel.currentRemoteDownloadState
          {
            let latestMessage = Self.formatDownloadProgress(
              progress: latestProgress,
              bytesWritten: latestWritten,
              bytesExpected: latestExpected
            )
            self.presentDownloadProgressAlert(name: latestName, message: latestMessage)
          }
        }
      }

    case .processing, .idle:
      if let alert = downloadProgressAlert {
        downloadProgressAlert = nil
        alert.dismiss(animated: true)
      }
    }
  }

  private func presentDownloadProgressAlert(name: String, message: String) {
    let alert = UIAlertController(
      title: "正在下载 \(name)",
      message: message,
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
      self?.downloadProgressAlert = nil
      self?.inputSchemaViewModel.cancelActiveRemoteDownload()
    })
    downloadProgressAlert = alert
    present(alert, animated: true)
  }

  private static func formatDownloadProgress(
    progress: Double?,
    bytesWritten: Int64,
    bytesExpected: Int64
  ) -> String {
    let writtenText = ByteCountFormatter.string(fromByteCount: bytesWritten, countStyle: .file)
    if let progress, bytesExpected > 0 {
      let percent = Int((progress * 100).rounded())
      let expectedText = ByteCountFormatter.string(fromByteCount: bytesExpected, countStyle: .file)
      return "\(percent)%（\(writtenText) / \(expectedText)）"
    }
    if bytesWritten > 0 {
      return "已下载 \(writtenText)"
    }
    return "正在连接服务器……"
  }

  private func reloadItems() {
    items = store.items(for: kind)
    tableView.backgroundView?.isHidden = !items.isEmpty
    tableView.reloadData()
  }

  @objc private func addResourceTapped() {
    presentEditor(for: nil)
  }

  private func presentEditor(for item: RemoteResourceItem?) {
    let editor = RemoteResourceEditorViewController(
      kind: kind,
      item: item,
      store: store
    ) { [weak self] in
      self?.reloadItems()
    }
    navigationController?.pushViewController(editor, animated: true)
  }

  private func confirmDownload(for item: RemoteResourceItem) {
    switch kind {
    case .inputSchema:
      let licenseSuffix = item.license.map { "（\($0)）" } ?? ""
      let alert = UIAlertController(
        title: "安装「\(item.name)」\(licenseSuffix)？",
        message: "「覆盖」只换掉同名文件，词库还在。「替换」先清空整个 Rime 文件夹，包括词库和配置。",
        preferredStyle: .alert
      )
      alert.addAction(UIAlertAction(title: "覆盖", style: .default) { [weak self] _ in
        guard let self else { return }
        Task {
          await self.inputSchemaViewModel.downloadAndInstallRemoteInputSchema(item, installType: .overwrite)
        }
      })
      alert.addAction(UIAlertAction(title: "替换", style: .destructive) { [weak self] _ in
        guard let self else { return }
        Task {
          await self.inputSchemaViewModel.downloadAndInstallRemoteInputSchema(item, installType: .replace)
        }
      })
      alert.addAction(UIAlertAction(title: "取消", style: .cancel))
      present(alert, animated: true)

    case .grammarModel:
      let alert = UIAlertController(title: "下载「\(item.name)」？", message: nil, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "下载", style: .default) { [weak self] _ in
        guard let self else { return }
        Task {
          await self.inputSchemaViewModel.downloadAndInstallGrammarModel(item)
        }
      })
      alert.addAction(UIAlertAction(title: "取消", style: .cancel))
      present(alert, animated: true)
    }
  }

  private func confirmDelete(for item: RemoteResourceItem) {
    alertConfirm(
      alertTitle: "删除「\(item.name)」？",
      confirmTitle: "删除",
      confirmCallback: { [weak self] in
        guard let self else { return }
        self.store.delete(id: item.id, kind: self.kind)
        self.reloadItems()
      }
    )
  }

  private func makeDownloadButton(for item: RemoteResourceItem) -> UIButton {
    let button = UIButton(type: .system)
    let symbolConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
    button.setImage(UIImage(systemName: "arrow.down.circle.fill", withConfiguration: symbolConfig), for: .normal)
    button.tintColor = .systemBlue
    button.sizeToFit()
    button.frame = CGRect(x: 0, y: 0, width: max(36, button.bounds.width), height: 36)
    button.addAction(
      UIAction { [weak self] _ in
        self?.confirmDownload(for: item)
      },
      for: .touchUpInside
    )
    return button
  }
}

extension RemoteResourceListViewController: UITableViewDataSource {
  func numberOfSections(in tableView: UITableView) -> Int {
    1
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    items.count
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier, for: indexPath)
    let item = items[indexPath.row]

    var config = UIListContentConfiguration.subtitleCell()
    config.text = item.name
    config.textProperties.numberOfLines = 1
    if let license = item.license, !license.isEmpty {
      config.secondaryText = "\(license) · \(item.downloadURL.absoluteString)"
    } else {
      config.secondaryText = item.downloadURL.absoluteString
    }
    config.secondaryTextProperties.color = .secondaryLabel
    config.secondaryTextProperties.numberOfLines = 2
    config.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle

    cell.contentConfiguration = config
    cell.accessoryView = makeDownloadButton(for: item)
    return cell
  }
}

extension RemoteResourceListViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let item = items[indexPath.row]
    presentEditor(for: item)
  }

  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    let item = items[indexPath.row]
    let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
      self?.confirmDelete(for: item)
      completion(false)
    }
    let config = UISwipeActionsConfiguration(actions: [deleteAction])
    config.performsFirstActionWithFullSwipe = false
    return config
  }
}
