//
//  KeyFont.swift
//
//  选按键字体：没下载的先下载，换好后通知键盘和页面上的预览。
//

import HamsterKeyboardKit
import HamsterKit
import UIKit

@MainActor
public final class KeyFont: ObservableObject {
  public static let shared = KeyFont()

  @Published private(set) var active = KeyboardFonts.active
  /// 正在下载的字体，0...1
  @Published private(set) var progress: [String: Double] = [:]
  @Published var problem = ""
  /// 变了，预览就重画
  @Published private(set) var version = 0

  /// App 启动时调用一次
  public func start() {
    AppearanceSignal.listen()
    refresh()
    // 下载过的苹果字体，每次启动要请系统重新备好
    KeyboardFonts.prepare(active, download: false) { [weak self] isReady in if isReady { self?.refresh() } }
  }

  /// nil 表示跟随皮肤
  func choose(_ id: String?) {
    problem = ""
    guard let id = id, KeyboardFonts.needsDownload(id) else { return apply(id) }
    // 衬线和圆体的英文部分是系统自带的，可以先用上
    if [KeyboardFonts.serif, KeyboardFonts.rounded].contains(id) { apply(id) }
    download(id) { [weak self] in self?.apply(id) }
  }

  /// 只下载，不改自己选的字体。皮肤里指定的字体用
  func download(_ id: String, done: (() -> Void)? = nil) {
    guard KeyboardFonts.needsDownload(id), progress[id] == nil else { return }
    progress[id] = 0
    Task {
      do {
        try await KeyboardFonts.fetch(id) { [weak self] in self?.progress[id] = $0 }
        progress[id] = nil
        if let done = done { done() } else { refresh(); AppearanceSignal.post() }
      } catch {
        progress[id] = nil
        problem = error.localizedDescription
      }
    }
  }

  private func apply(_ id: String?) {
    KeyboardFonts.selected = id
    refresh()
    AppearanceSignal.post()
  }

  func refresh() {
    KeyboardFonts.skin = SkinStore.current.flatMap { try? SkinStore.load($0) }?.font
    active = KeyboardFonts.active
    version += 1
  }
}
