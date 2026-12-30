//
//  File.swift
//
//
//  Created by morse on 2023/7/7.
//

import Combine
import HamsterKeyboardKit
import HamsterKit
import ProgressHUD
import UIKit

public class AboutViewModel: ObservableObject {
  init() {}

  @Published
  public var displayOpenSourceView = false

  private let restUISettingsSubject = PassthroughSubject<() -> Void, Never>()
  public var restUISettingsPublished: AnyPublisher<() -> Void, Never> {
    restUISettingsSubject.eraseToAnyPublisher()
  }

  private let exportConfigurationSubject = PassthroughSubject<URL, Never>()
  public var exportConfigurationPublished: AnyPublisher<URL, Never> {
    exportConfigurationSubject.eraseToAnyPublisher()
  }

  lazy var settingItems: [SettingSectionModel] = [
    .init(items: [
      .init(text: "RIME 版本", secondaryText: AppInfo.rimeVersion, type: .settings, buttonAction: {
        UIPasteboard.general.string = AppInfo.rimeVersion
        await ProgressHUD.success("已复制", interaction: false, delay: 1.5)
      }),
      .init(text: "许可证", secondaryText: "MIT", type: .settings, buttonAction: {
        let link = "https://github.com/imfuxiao/Hamster/blob/main/LICENSE.txt"
        if let url = URL(string: link) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url)
          }
        }
      }),
      .init(text: "许可证说明", secondaryText: "LICENSING.md", type: .settings, buttonAction: {
        let link = "https://github.com/imfuxiao/Hamster/blob/main/LICENSING.md"
        if let url = URL(string: link) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url)
          }
        }
      }),
      .init(text: "项目主页", secondaryText: "GitHub", type: .settings, buttonAction: {
        let link = "https://github.com/AlbertAlchemist/ios-rime-keyboard"
        if let url = URL(string: link) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url)
          }
        }
      }),
      .init(text: "基于仓输入法", secondaryText: "GitHub", type: .settings, buttonAction: {
        let link = "https://github.com/imfuxiao/Hamster"
        if let url = URL(string: link) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url)
          }
        }
      }),
      .init(text: "开源许可", accessoryType: .disclosureIndicator, type: .navigation, navigationAction: { [unowned self] in displayOpenSourceView = true })
    ]),

    .init(
      items: [
        .init(text: "重置界面设置", textTintColor: .systemRed, type: .button, buttonAction: { [unowned self] in
          self.restUISettingsSubject.send {
            HamsterAppDependencyContainer.shared.resetAppConfiguration()
          }
        })
      ]),

    .init(
      items: [
        .init(text: "导出界面设置", type: .button, buttonAction: { [unowned self] in
          let appConfig = HamsterAppDependencyContainer.shared.applicationConfiguration
          let url = FileManager.hamsterAppConfigFileOnUserData
          do {
            try HamsterConfigurationRepositories.shared.saveToYAML(config: appConfig, path: url)
            exportConfigurationSubject.send(url)
          } catch {
            await ProgressHUD.failed("导出失败")
          }
        })
      ])
  ]
}
