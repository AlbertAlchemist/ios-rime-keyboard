//
//  AppearanceSignal.swift
//
//  App 里改了字体、皮肤或设置，通知正开着的键盘马上换上。只是一个信号，不带内容。
//

import Foundation

public enum AppearanceSignal {
  public static let received = Notification.Name("mykeys.appearanceChanged")
  private static let name = "mykeys.app.appearance" as CFString
  private static var isListening = false

  public static func post() {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name), nil, nil, true)
  }

  /// 键盘进程里调用一次，之后收到就转成普通通知
  public static func listen() {
    guard !isListening else { return }
    isListening = true
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
      DispatchQueue.main.async { NotificationCenter.default.post(name: AppearanceSignal.received, object: nil) }
    }, name, nil, .deliverImmediately)
  }
}
