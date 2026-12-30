//
//  BackupViewController.swift
//  Hamster
//
//  Created by morse on 2023/6/14.
//

import Combine
import HamsterUIKit
import UIKit

class BackupViewController: NibLessViewController {
  // MARK: properties

  private let backupViewModel: BackupViewModel
  private var subscriptions = Set<AnyCancellable>()

  // MARK: methods

  init(backupViewModel: BackupViewModel) {
    self.backupViewModel = backupViewModel
    super.init()

    backupViewModel.$backupSwipeAction
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] action in
        guard let action = action else { return }
        swipeActionHandled(action: action)
      }.store(in: &subscriptions)
  }

  override func loadView() {
    title = "备份与恢复"
    view = BackupRootView(backupViewModel: backupViewModel)
  }

  func swipeActionHandled(action: BackupSwipeAction) {
    switch action {
    case .delete:
      deleteBackupAction()
    case .rename:
      renameAction()
    case .restore:
      restoreAction()
    }
  }

  func restoreAction() {
    guard let selectFile = backupViewModel.selectFile else { return }
    alertConfirm(alertTitle: "恢复这个备份？", message: "现在的方案和设置会被覆盖。", confirmTitle: "恢复") { [unowned self] in
      Task {
        await backupViewModel.restore(fileInfo: selectFile)
      }
    }
  }

  func deleteBackupAction() {
    let alertController = UIAlertController(title: "删除这个备份？", message: "不能恢复。", preferredStyle: .alert)
    alertController.addAction(UIAlertAction(title: "删除", style: .destructive, handler: { [unowned self] _ in
      Task {
        guard let selectFile = backupViewModel.selectFile else { return }
        do {
          try self.backupViewModel.deleteBackupFile(selectFile.url)
        } catch {
          presentError(error: ErrorMessage(title: "删除文件", message: "删除失败"))
        }
        self.backupViewModel.loadBackupFiles()
      }
    }))
    alertController.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
    present(alertController, animated: true, completion: nil)
  }

  func renameAction() {
    let alertController = UIAlertController(title: "改名", message: nil, preferredStyle: .alert)
    alertController.addTextField { $0.placeholder = "新名称" }
    alertController.addAction(UIAlertAction(title: "好", style: .default, handler: { [unowned self, alertController] _ in
      Task {
        guard let textFields = alertController.textFields else { return }
        guard let selectFile = backupViewModel.selectFile else { return }
        let newFileName = textFields[0].text ?? ""
        guard !newFileName.isEmpty else { return }
        try await self.backupViewModel.renameBackupFile(at: selectFile.url, newFileName: newFileName)
        self.backupViewModel.loadBackupFiles()
      }
    }))
    alertController.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
    present(alertController, animated: true)
  }
}
