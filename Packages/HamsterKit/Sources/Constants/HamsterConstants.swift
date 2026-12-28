//
//  HamsterConstants.swift
//
//
//  Created by morse on 2023/7/3.
//

import Foundation

/// Hamster 应用常量
public enum HamsterConstants {
  /// 工程里写的 AppGroup ID
  public static let baseAppGroupName = "group.mykeys.app"

  /// 实际可用的 AppGroup ID
  /// 自签工具都会改掉组名：SideStore / AltStore 把新名字写进 Info.plist 的 ALTAppGroups，
  /// iloader 等只写在签名描述文件里，所以两处都看，取第一个真能打开的
  public static let appGroupName: String = {
    let listed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
    let candidates = groupCandidates(listed: listed, profile: profile)
    return candidates.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil } ?? baseAppGroupName
  }()

  /// 可能的组名，最像本应用的排前面
  static func groupCandidates(listed: [String], profile: Data?) -> [String] {
    let all = listed + profileGroups(profile) + [baseAppGroupName]
    return all.filter { $0.hasPrefix(baseAppGroupName) } + all.filter { !$0.hasPrefix(baseAppGroupName) }
  }

  /// 描述文件是签过名的二进制，中间夹着一段 plist 明文
  private static func profileGroups(_ profile: Data?) -> [String] {
    guard let profile,
          let start = profile.range(of: Data("<?xml".utf8)),
          let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound ..< profile.endIndex),
          let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound ..< end.upperBound], format: nil) as? [String: Any],
          let entitlements = plist["Entitlements"] as? [String: Any]
    else { return [] }
    return entitlements["com.apple.security.application-groups"] as? [String] ?? []
  }

  /// AppGroup 共享目录是否真的可用
  public static let appGroupAvailable =
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName) != nil

  /// 共享目录；签名没带上 AppGroup 时退回自己的目录，不闪退（此时 App 与键盘不互通）
  public static var sharedContainerURL: URL {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  }

  /// iCloud ID
  public static let iCloudID = "iCloud.mykeys.app"

  /// 免费签名没有 iCloud 权限，用到 CloudKit 会直接闪退
  public static let cloudKitEnabled = false

  /// keyboard Bundle ID
  public static let keyboardBundleID = "mykeys.app.keyboard"

  /// 跳转至系统添加键盘URL
  public static let addKeyboardPath = "app-settings:root=General&path=Keyboard/KEYBOARDS"

  // MARK: RIME 数据目录常量

  /// RIME 预先构建的数据目录中
  public static let rimeSharedSupportPathName = "SharedSupport"

  /// RIME UserData目录
  public static let rimeUserPathName = "Rime"

  /// RIME 内置输入方案及配置zip包
  public static let inputSchemaZipFile = "SharedSupport.zip"

  /// 默认内置输入方案目录/包名（CC BY 4.0）
  public static let defaultRimeSchemaName = "wanxiang-mini"

  /// 默认内置输入方案 schema_id
  public static let defaultRimeSchemaId = "wanxiang"

  /// 首次启动或重置时选用哪个方案，按先后顺序；装了自己的词库（白霜）就优先用它
  public static let preferredRimeSchemaIds = ["rime_frost", defaultRimeSchemaId]

  /// 仓内置用户方案 zip 包文件名
  public static let userDataZipFile = "\(defaultRimeSchemaName).zip"

  /// APP URL
  /// 注意: 此值需要与info.plist中的参数保持一致
  public static let appURL = "mykeys://mykeys.app"
}
