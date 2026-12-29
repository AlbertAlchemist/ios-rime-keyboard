//
//  IntentProvider.swift
//  Hamster
//
//  Created by morse on 2023/9/25.
//

import AppIntents
import HamsteriOS

@available(iOS 16.0, *)
struct IntentProvider: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    return [
      AppShortcut(
        intent: RimeSyncIntent(),
        phrases: ["\(.applicationName) RIME Sync", "\(.applicationName) RIME 同步"]
      ),
      AppShortcut(
        intent: RimeDeployIntent(),
        phrases: ["\(.applicationName) RIME Deploy", "\(.applicationName) RIME 重新部署"]
      ),
    ]
  }
}

/// 放进自动化里，可以比系统后台更准时。没满一个月时马上结束
@available(iOS 16.0, *)
struct CheckUpdateIntent: AppIntent {
  static var title: LocalizedStringResource = "检查阳的更新"
  static var description = IntentDescription("每月检查一次白霜词库和免费模型，有新的就换上。没到时间会马上结束。")
  static var openAppWhenRun: Bool { true }

  @MainActor
  func perform() async throws -> some IntentResult {
    await AutoUpdate.shared.runIfDue()
    return .result()
  }
}
