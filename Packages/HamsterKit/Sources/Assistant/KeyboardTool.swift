//
//  KeyboardTool.swift
//
//  工具栏上的按钮。App 里选哪些直接显示，其余的收在「更多」里。
//

import Foundation

public enum KeyboardTool: String, CaseIterable, Identifiable {
  case emoji, clipboard, edit, language, voice, translate, script, apple, settings, dismiss

  public var id: String { rawValue }

  /// 语音默认不占位置：按住空格就能说话
  public static let standard: [KeyboardTool] = [.emoji, .clipboard, .edit, .language, .dismiss]

  public var title: String {
    switch self {
    case .emoji: return "表情"
    case .clipboard: return "剪贴板"
    case .edit: return "编辑"
    case .language: return "中英切换"
    case .voice: return "语音"
    case .translate: return "翻译"
    case .script: return "简繁切换"
    case .apple: return "Apple 智能"
    case .settings: return "设置"
    case .dismiss: return "收起键盘"
    }
  }

  public var symbol: String {
    switch self {
    case .emoji: return "face.smiling"
    case .clipboard: return "clipboard"
    case .edit: return "character.cursor.ibeam"
    case .language: return "globe"
    case .voice: return "mic"
    case .translate: return "character.bubble"
    case .script: return "arrow.left.arrow.right"
    case .apple: return "sparkles"
    case .settings: return "gearshape"
    case .dismiss: return "chevron.down"
    }
  }

  /// 没有直接显示的
  public static func hidden(from shown: [KeyboardTool]) -> [KeyboardTool] {
    allCases.filter { !shown.contains($0) }
  }

  /// 读取保存的顺序，跳过不认识的和重复的
  static func parse(_ names: [String]?) -> [KeyboardTool] {
    guard let names = names else { return standard }
    return names.compactMap(KeyboardTool.init).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
  }
}
