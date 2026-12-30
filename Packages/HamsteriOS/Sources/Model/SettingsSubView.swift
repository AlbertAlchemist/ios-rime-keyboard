//
//  File.swift
//
//
//  Created by morse on 2023/7/7.
//

import Foundation

/// 主页设置子页面
public enum SettingsSubView: String {
  /// 输入方案页面
  case inputSchema
  
  /// 输入方案上传页面
  case uploadInputSchema
  
  /// 文件管理页面
  case finder
  
  /// 键盘设置页面
  case keyboardSettings
  
  /// 键盘配色页面
  case colorSchema
  
  /// 反馈设置页面
  case feedback
  
  /// iCloud页面
  case iCloud
  
  /// 备份页面
  case backup
  
  /// RIME 页面
  case rime
  
  /// 关于页面
  case about

  /// 翻译与语音页面
  case assistant

  /// 皮肤页面
  case skin

  /// 字体页面
  case font

  /// 工具栏按钮页面
  case toolbarItems

  /// 按键纠错页面
  case keyCorrection

  /// 语言模型页面
  case languageModel

  /// 自动更新页面
  case autoUpdate

  /// MCP 页面
  case mcp

  /// 联网调试页面
  case liveStyle

  /// 键盘布局页面
  case keyboardLayout

  /// 候选栏页面
  case candidateBar

  /// 高级页面
  case advanced

  /// 主页面
  case main

  /// 空页面
  case none
}
