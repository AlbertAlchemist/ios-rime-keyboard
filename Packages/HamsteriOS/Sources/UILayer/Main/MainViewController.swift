//
//  File.swift
//
//
//  Created by morse on 2023/7/5.
//

import Combine
import HamsterUIKit
import UIKit

protocol SubViewControllerFactory {
  func makeSettingsViewController() -> SettingsViewController
  func makeInputSchemaViewController() -> InputSchemaViewController
  func makeFinderViewController() -> FinderViewController
  func makeKeyboardSettingsViewController() -> KeyboardSettingsViewController
  func makeKeyboardFeedbackViewController() -> KeyboardFeedbackViewController
  func makeUploadInputSchemaViewController() -> UploadInputSchemaViewController
  func makeBackupViewController() -> BackupViewController
  func makeAboutViewController() -> AboutViewController
  func makeRimeViewController() -> RimeViewController
}

open class MainViewController: UISplitViewController {
  private let mainViewModel: MainViewModel
  private let subViewControllerFactory: SubViewControllerFactory
  private let settingsViewController: SettingsViewController

  private lazy var inputSchemaViewController: InputSchemaViewController
    = subViewControllerFactory.makeInputSchemaViewController()

  private lazy var finderViewController: FinderViewController
    = subViewControllerFactory.makeFinderViewController()

  private lazy var keyboardSettingsViewController: KeyboardSettingsViewController
    = subViewControllerFactory.makeKeyboardSettingsViewController()

  private lazy var keyboardFeedbackViewController: KeyboardFeedbackViewController
    = subViewControllerFactory.makeKeyboardFeedbackViewController()

  private lazy var uploadInputSchemaViewController: UploadInputSchemaViewController
    = subViewControllerFactory.makeUploadInputSchemaViewController()

  private lazy var rimeViewController: RimeViewController
    = subViewControllerFactory.makeRimeViewController()

  private lazy var backupViewController: BackupViewController
    = subViewControllerFactory.makeBackupViewController()

  private lazy var aboutViewController: AboutViewController
    = subViewControllerFactory.makeAboutViewController()

  private lazy var primaryNavigationViewController: UINavigationController = {
    let vc = UINavigationController(rootViewController: settingsViewController)
    vc.navigationBar.prefersLargeTitles = true
    return vc
  }()

  private lazy var secondaryNavigationViewController: UINavigationController = {
    let vc = UINavigationController(rootViewController: aboutViewController)
    return vc
  }()

  private var subscriptions = Set<AnyCancellable>()

  init(mainViewModel: MainViewModel, subViewControllerFactory: SubViewControllerFactory) {
    self.mainViewModel = mainViewModel
    self.subViewControllerFactory = subViewControllerFactory
    self.settingsViewController = subViewControllerFactory.makeSettingsViewController()

    super.init(style: .doubleColumn)
    self.delegate = self
    // primary 视图始终可见
    self.presentsWithGesture = false
    self.preferredDisplayMode = .twoBesideSecondary
    self.preferredSplitBehavior = .tile
    self.displayModeButtonVisibility = .never
    self.showsSecondaryOnlyButton = false
    self.setViewController(primaryNavigationViewController, for: .primary)
    self.setViewController(secondaryNavigationViewController, for: .secondary)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

// MARK: - override UIViewController

extension MainViewController {
  override open func viewDidLoad() {
    super.viewDidLoad()

    /// 动态控制导航
    mainViewModel.subViewPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] in
        self.navigationResponse(to: $0)
      }
      .store(in: &subscriptions)

    mainViewModel.pushSubject
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] in push($0) }
      .store(in: &subscriptions)

    mainViewModel.shortcutItemTypePublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] type in
        Task {
          switch type {
          case .rimeDeploy:
            await rimeViewController.rimeViewModel.rimeDeploy()
          case .rimeSync:
            await rimeViewController.rimeViewModel.rimeSync()
          default:
            break
          }
        }
      }
      .store(in: &subscriptions)
  }
}

// MARK: - implementation UISplitViewControllerDelegate

extension MainViewController: UISplitViewControllerDelegate {
  public func splitViewController(_ svc: UISplitViewController, topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column) -> UISplitViewController.Column {
    /// 首选显示 primary 列
    return .primary
  }
}

// MARK: - custom method

extension MainViewController {
  func navigationResponse(to subView: SettingsSubView) {
    if subView == .main { presentMainViewController() }
    guard let page = controller(for: subView) else { return }
    primaryNavigationViewController.popToRootViewController(animated: false)
    if isCollapsed {
      primaryNavigationViewController.pushViewController(page, animated: true)
    } else {
      secondaryNavigationViewController.viewControllers = [page]
    }
  }

  /// 在现在这一页上面打开
  func push(_ subView: SettingsSubView) {
    let navigation = isCollapsed ? primaryNavigationViewController : secondaryNavigationViewController
    guard let page = controller(for: subView), !navigation.viewControllers.contains(page) else { return }
    navigation.pushViewController(page, animated: true)
  }

  private func controller(for subView: SettingsSubView) -> UIViewController? {
    let page: UIViewController
    switch subView {
    case .inputSchema: page = inputSchemaViewController
    case .finder: page = finderViewController
    case .uploadInputSchema: page = uploadInputSchemaViewController
    case .keyboardSettings: page = keyboardSettingsViewController
    case .keyboardLayout: page = keyboardSettingsViewController.keyboardLayoutViewController
    case .candidateBar: page = keyboardSettingsViewController.toolbarSettingsViewController
    case .colorSchema: page = ColorSchemeViewController()
    case .feedback: page = keyboardFeedbackViewController
    case .rime: page = rimeViewController
    // 没有 iCloud 权限，旧链接打开备份页
    case .backup, .iCloud: page = backupViewController
    case .about: page = aboutViewController
    case .assistant: page = AssistantSettingsViewController()
    case .skin: page = SkinViewController()
    case .font: page = FontViewController()
    case .toolbarItems: page = ToolbarItemsViewController()
    case .keyCorrection: page = KeyCorrectionViewController()
    case .languageModel: page = LanguageModelViewController()
    case .autoUpdate: page = AutoUpdateViewController()
    case .mcp: page = MCPViewController()
    case .liveStyle: page = LiveStyleViewController()
    case .advanced: page = AdvancedViewController()
    case .main, .none: return nil
    }
    page.navigationItem.largeTitleDisplayMode = .never
    return page
  }

  func presentMainViewController() {
    primaryNavigationViewController.popToRootViewController(animated: false)
  }
}
