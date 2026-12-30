//
//  RimeViewController.swift
//  Hamster
//
//  Created by morse on 2023/6/15.
//

import Combine
import HamsterUIKit
import UIKit

public class RimeViewController: NibLessViewController {
  public let rimeViewModel: RimeViewModel
  private lazy var finderViewModel = FinderViewModel()
  private var subscriptions = Set<AnyCancellable>()
  private lazy var rimeLoggerViewController = RimeLoggerViewController(finderViewModel: finderViewModel)

  init(rimeViewModel: RimeViewModel) {
    self.rimeViewModel = rimeViewModel
    super.init()

    combine()
  }

  func combine() {
    self.rimeViewModel.openRimeLoggerViewPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] _ in
        presentRimeLogger()
      }
      .store(in: &subscriptions)

    finderViewModel.presentTextEditorPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] in
        presentTextEditor(fileURL: $0)
      }
      .store(in: &subscriptions)

    self.rimeViewModel.rimeRestPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] rest in
        alertConfirm(alertTitle: "重置 RIME？", message: "导入的方案、改过的配置和键盘记住的词都会清空，键盘设置恢复默认。不能恢复。", confirmTitle: "重置", confirmCallback: {
          rest()
        })
      }
      .store(in: &subscriptions)
  }
}

// MARK: override UIViewController

public extension RimeViewController {
  override func loadView() {
    title = "RIME"
    view = RimeRootView(rimeViewModel: rimeViewModel)
  }

  func presentRimeLogger() {
    self.navigationController?.pushViewController(rimeLoggerViewController, animated: true)
  }

  func presentTextEditor(fileURL: URL) {
    let textVC = TextEditorViewController(fileURL: fileURL, enableEditorState: false)
    navigationController?.pushViewController(textVC, animated: true)
  }
}
