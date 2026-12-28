//
//  ToolbarItemsViewController.swift
//
//  选择工具栏上直接显示哪些按钮、怎么排。
//

import HamsterKit
import SwiftUI
import UIKit

final class ToolbarItemsViewController: UIHostingController<ToolbarItemsView> {
  init() {
    super.init(rootView: ToolbarItemsView())
    title = "工具栏"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct ToolbarItemsView: View {
  @State private var shown = AssistantSettings.toolbarItems
  @State private var holdSpaceToTalk = AssistantSettings.holdSpaceToTalk

  var body: some View {
    List {
      Section {
        ForEach(shown) { item in
          row(item, symbol: "minus.circle.fill", color: .red, label: "收进更多") { shown.removeAll { $0 == item } }
        }
        .onMove { shown.move(fromOffsets: $0, toOffset: $1) }
      } header: {
        Text("直接显示")
      } footer: {
        Text("按住右边的横线拖动可以排顺序。放四五个最清爽。")
      }

      Section {
        ForEach(KeyboardTool.hidden(from: shown)) { item in
          row(item, symbol: "plus.circle.fill", color: .green, label: "直接显示") { shown.append(item) }
        }
      } header: {
        Text("收在「更多」里")
      }

      Section {
        Toggle("按住空格说话", isOn: $holdSpaceToTalk)
          .onChange(of: holdSpaceToTalk) { AssistantSettings.holdSpaceToTalk = $0 }
      } footer: {
        Text("关掉后，按住空格是移动光标。")
      }

      Section {
        Button("恢复默认") { withAnimation { shown = KeyboardTool.standard } }
          .disabled(shown == KeyboardTool.standard)
      } footer: {
        Text("改动会马上保存，下次弹出键盘时生效。")
      }
    }
    // 一直可以拖动，不用先点「编辑」
    .environment(\.editMode, .constant(.active))
    .onChange(of: shown) { AssistantSettings.toolbarItems = $0 }
  }

  private func row(_ item: KeyboardTool, symbol: String, color: Color, label: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 14) {
      Button { withAnimation { action() } } label: {
        Image(systemName: symbol).font(.title3).foregroundColor(color)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel("\(item.title)：\(label)")
      Image(systemName: item.symbol).frame(width: 26)
      Text(item.title)
    }
  }
}
