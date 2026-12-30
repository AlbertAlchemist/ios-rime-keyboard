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
  @State private var recordClipboard = AssistantSettings.recordClipboard
  @State private var asksToReset = false

  var body: some View {
    List {
      Section {
        ForEach(shown) { item in
          row(item, symbol: "minus.circle.fill", color: .red, label: "收进更多") { shown.removeAll { $0 == item } }
        }
        .onMove { shown.move(fromOffsets: $0, toOffset: $1) }
      }

      Section("更多") {
        ForEach(KeyboardTool.hidden(from: shown)) { item in
          row(item, symbol: "plus.circle.fill", color: .green, label: "直接显示") { shown.append(item) }
        }
      }

      Section {
        Toggle("记录复制的文字", isOn: $recordClipboard)
          .onChange(of: recordClipboard) { AssistantSettings.recordClipboard = $0 }
        PageRow(title: "候选栏", page: .candidateBar)
      }

      if shown != KeyboardTool.standard {
        Section { Button("恢复默认") { asksToReset = true } }
      }
    }
    // 一直可以拖动，不用先点「编辑」
    .environment(\.editMode, .constant(.active))
    .onChange(of: shown) { AssistantSettings.toolbarItems = $0 }
    .confirmationDialog("恢复默认？", isPresented: $asksToReset, titleVisibility: .visible) {
      Button("恢复", role: .destructive) { withAnimation { shown = KeyboardTool.standard } }
    }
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
