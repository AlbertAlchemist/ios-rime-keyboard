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
    // Journal 和圆体的英文部分是系统自带的，可以先用上
    if [KeyboardFonts.journal, KeyboardFonts.rounded].contains(id) { apply(id) }
    guard progress[id] == nil else { return }
    progress[id] = 0
    KeyboardFonts.prepare(id, download: true, progress: { [weak self] in self?.progress[id] = $0 }) { [weak self] isReady in
      self?.progress[id] = nil
      if isReady { self?.apply(id) } else { self?.problem = "「\(KeyboardFonts.title(id))」没下载成，连上网再点一次" }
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
