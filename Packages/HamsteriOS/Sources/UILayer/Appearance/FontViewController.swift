//
//  FontViewController.swift
//
//  选按键上的字用什么字体。候选词和其他地方不变。
//

import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class FontViewController: UIHostingController<FontView> {
  init() {
    super.init(rootView: FontView())
    title = "按键字体"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct FontView: View {
  @ObservedObject private var font = KeyFont.shared
  @State private var chinese: [KeyboardFonts.Choice] = []
  @State private var english: [KeyboardFonts.Choice] = []
  @State private var imported = KeyboardFonts.imported()
  @State private var picksFile = false
  @State private var removing: KeyboardFonts.Choice?

  var body: some View {
    Form {
      Section {
        KeyboardPicture(version: font.version)
        Picker("按键字体", selection: Binding(get: { font.active }, set: { font.choose($0) })) {
          Text("原版").tag(KeyboardFonts.system)
          Text("Journal").tag(KeyboardFonts.journal)
        }
        .pickerStyle(.segmented)
        if let progress = font.progress[KeyboardFonts.journal] {
          ProgressView("正在下载 Journal……", value: progress).font(.footnote)
        } else if font.active == KeyboardFonts.journal, KeyboardFonts.needsDownload(KeyboardFonts.journal) {
          Button("下载 Journal") { font.choose(KeyboardFonts.journal) }
        }
        if !font.problem.isEmpty { Text(font.problem).font(.footnote).foregroundColor(.red) }
      } footer: {
        Text("只换按键上的字，候选词不变。Journal 是 Fontourist 的手写字体，个人和商业使用都免费，第一次选时从作者网站下载。正开着的键盘马上就变。")
      }

      Section {
        if KeyboardFonts.skin != nil { row(.init(id: "", title: "跟随皮肤：\(KeyboardFonts.title(KeyboardFonts.skin ?? ""))")) }
        ForEach([KeyboardFonts.serif, KeyboardFonts.rounded], id: \.self) {
          row(.init(id: $0, title: KeyboardFonts.title($0), isReady: !KeyboardFonts.needsDownload($0)))
        }
        ForEach(imported) { item in
          row(item).swipeActions { Button("删除", role: .destructive) { removing = item } }
        }
        Button("导入字体文件") { picksFile = true }
      } header: {
        Text("更多字体")
      } footer: {
        Text("可以导入 ttf、otf、ttc。字体里没有的字用原版补上。")
      }

      Section {
        ForEach(english) { row($0) }
      } header: {
        Text("英文字体")
      } footer: {
        Text("手机自带，或由苹果提供下载。带云朵的点一下就下载，不占这个 App 的大小。")
      }

      Section {
        ForEach(chinese) { row($0) }
      } header: {
        Text("中文字体")
      } footer: {
        Text("按键上的字母也会变，不只是「换行」这些汉字。")
      }
    }
    // 下载完一个，云朵标记要跟着变
    .task(id: font.progress.isEmpty) {
      let lists = await Task.detached {
        (KeyboardFonts.downloadable(chinese: true), KeyboardFonts.installed(), KeyboardFonts.downloadable(chinese: false))
      }.value
      chinese = lists.0
      // 下载过的会同时出现在两边
      let names = Set((lists.0 + lists.1).map(\.id))
      english = (lists.1 + lists.2.filter { !names.contains($0.id) }).sorted { $0.title < $1.title }
    }
    .fileImporter(isPresented: $picksFile, allowedContentTypes: [.font]) { result in
      do {
        let url = try result.get()
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let id = try KeyboardFonts.add(url)
        imported = KeyboardFonts.imported()
        font.choose(id)
      } catch { font.problem = error.localizedDescription }
    }
    .alert("删除「\(removing?.title ?? "")」？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
      Button("删除", role: .destructive) {
        if let item = removing { try? KeyboardFonts.remove(item.id) }
        imported = KeyboardFonts.imported()
        font.refresh()
        AppearanceSignal.post()
      }
      Button("取消", role: .cancel) {}
    }
  }

  private func sample(_ id: String, _ size: CGFloat) -> Font { Font(KeyboardFonts.font(ofSize: size, id: id)) }

  private func isChosen(_ id: String) -> Bool {
    id.isEmpty ? KeyboardFonts.selected == nil : id == KeyboardFonts.selected
  }

  private func row(_ item: KeyboardFonts.Choice) -> some View {
    Button { font.choose(item.id.isEmpty ? nil : item.id) } label: {
      HStack {
        Text(item.title).font(sample(item.id.isEmpty ? KeyboardFonts.skin ?? KeyboardFonts.system : item.id, 17)).foregroundColor(.primary)
        Spacer()
        if let progress = font.progress[item.id] {
          ProgressView(value: progress).frame(width: 60)
        } else if isChosen(item.id) {
          Image(systemName: "checkmark").foregroundColor(.accentColor)
        } else if !item.isReady {
          Image(systemName: "icloud.and.arrow.down").foregroundColor(.secondary).accessibilityLabel("要下载")
        }
      }
    }
  }
}
