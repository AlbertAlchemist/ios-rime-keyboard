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
  @State private var imported = KeyboardFonts.imported()
  /// 正在用的是苹果的中文字体，还是英文字体
  @State private var usesChinese = false
  @State private var picksFile = false
  @State private var removing: KeyboardFonts.Choice?

  var body: some View {
    List {
      Section { KeyboardPicture(version: font.version) }

      Section {
        if let skin = KeyboardFonts.skin { FontRow(font: font, id: nil, title: "跟随皮肤", sample: skin) }
        ForEach(KeyboardFonts.builtIn, id: \.self) { FontRow(font: font, id: $0, title: KeyboardFonts.title($0), sample: $0, isReady: !KeyboardFonts.needsDownload($0)) }
        ForEach(imported) { item in
          FontRow(font: font, id: item.id, title: item.title, sample: item.id)
            .swipeActions { Button("删除", role: .destructive) { removing = item } }
        }
      }

      Section {
        ValueLink("英文字体", value: usesChinese ? "" : familyTitle) { FontListView(isChinese: false) }
        ValueLink("中文字体", value: usesChinese ? familyTitle : "") { FontListView(isChinese: true) }
      }
    }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button { picksFile = true } label: { Image(systemName: "plus") }.accessibilityLabel("导入字体文件")
      }
    }
    .task(id: font.version) {
      guard let id = KeyboardFonts.selected, id.hasPrefix("family:") else { return usesChinese = false }
      usesChinese = await Task.detached { KeyboardFonts.downloadable(chinese: true).contains { $0.id == id } }.value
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
    .problemAlert("没能换上", $font.problem)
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

  private var familyTitle: String {
    KeyboardFonts.selected.flatMap { $0.hasPrefix("family:") ? KeyboardFonts.title($0) : nil } ?? ""
  }
}

/// 手机自带和苹果提供下载的字体
private struct FontListView: View {
  let isChinese: Bool
  @ObservedObject private var font = KeyFont.shared
  @State private var fonts: [KeyboardFonts.Choice] = []
  @State private var search = ""

  var body: some View {
    List {
      if fonts.isEmpty { ProgressView().frame(maxWidth: .infinity) }
      ForEach(fonts.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) {
        FontRow(font: font, id: $0.id, title: $0.title, sample: $0.id, isReady: $0.isReady)
      }
    }
    .searchable(text: $search, prompt: "查找")
    .navigationTitle(isChinese ? "中文字体" : "英文字体")
    .navigationBarTitleDisplayMode(.inline)
    .problemAlert("没能换上", $font.problem)
    // 下载完一个，云朵标记要跟着变
    .task(id: font.progress.isEmpty) {
      let isChinese = self.isChinese
      fonts = await Task.detached {
        let chinese = KeyboardFonts.downloadable(chinese: true)
        guard !isChinese else { return chinese }
        // 下载过的会同时出现在两边
        let installed = KeyboardFonts.installed(), names = Set((chinese + installed).map(\.id))
        return (installed + KeyboardFonts.downloadable(chinese: false).filter { !names.contains($0.id) }).sorted { $0.title < $1.title }
      }.value
    }
  }
}

/// 一个字体，名字就用它自己写。没下载的点一下先下载再换上
private struct FontRow: View {
  @ObservedObject var font: KeyFont
  /// nil 表示跟随皮肤
  let id: String?
  let title: String
  let sample: String
  var isReady = true

  /// 没选过、皮肤也没指定，就是原版
  private var isChosen: Bool { id == KeyboardFonts.selected || id == KeyboardFonts.system && KeyboardFonts.selected == nil && KeyboardFonts.skin == nil }

  var body: some View {
    Button { font.choose(id) } label: {
      HStack {
        Text(title).font(Font(KeyboardFonts.font(ofSize: 17, id: sample))).foregroundColor(.primary)
        Spacer()
        if let progress = id.flatMap({ font.progress[$0] }) {
          ProgressView(value: progress).frame(width: 60)
        } else if isChosen {
          Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.accentColor)
        } else if !isReady {
          Image(systemName: "icloud.and.arrow.down").foregroundColor(.secondary).accessibilityLabel("要下载")
        }
      }
      .contentShape(Rectangle())
    }
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}
