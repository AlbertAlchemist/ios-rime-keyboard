//
//  SkinViewController.swift
//
//  皮肤列表：换皮肤，用照片做一个新的，进去细调。
//

import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit

final class SkinViewController: UIHostingController<SkinListView> {
  init() {
    super.init(rootView: SkinListView())
    title = "皮肤"
    rootView.open = { [weak self] id in self?.navigationController?.pushViewController(SkinEditorViewController(id: id), animated: true) }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

/// 现在的样子，深浅各一张
struct KeyboardPicture: View {
  /// 变了就重画
  var version: Int
  @State private var isDark = UITraitCollection.current.userInterfaceStyle == .dark
  @State private var image: UIImage?

  var body: some View {
    VStack(spacing: 10) {
      if let image = image {
        Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityLabel("键盘现在的样子")
      } else {
        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
      }
      Picker("预览", selection: $isDark) {
        Text("浅色").tag(false)
        Text("深色").tag(true)
      }
      .pickerStyle(.segmented)
    }
    .padding(.vertical, 6)
    .task(id: "\(version)\(isDark)") {
      // 连着改的时候只画最后一次
      if image != nil { try? await Task.sleep(nanoseconds: 250_000_000) }
      if !Task.isCancelled { image = KeyboardSnapshot.image(dark: isDark) }
    }
  }
}

struct SkinListView: View {
  var open: (String) -> Void = { _ in }
  @State private var ids = SkinStore.list()
  @State private var current = SkinStore.current
  @State private var version = 0
  @State private var isVisible = false
  @State private var request: ImageRequest?
  @State private var removing: String?
  @State private var problem = ""
  @State private var sample = ""

  var body: some View {
    Form {
      Section {
        KeyboardPicture(version: version)
        TextField("点这里弹出键盘，试试手感", text: $sample)
      } footer: {
        Text("键盘最下面放地球和话筒的一条由系统画，皮肤盖不到。")
      }

      Section {
        row(nil, "原版")
        ForEach(ids, id: \.self) { id in
          row(id, (try? SkinStore.load(id).name) ?? id)
            .swipeActions { Button("删除", role: .destructive) { removing = id } }
        }
        if !problem.isEmpty { Text(problem).font(.footnote).foregroundColor(.red) }
      } header: {
        Text("皮肤")
      }

      Section {
        Button("用照片做一个") {
          request = ImageRequest(ratio: SkinStarter.ratio) { image in make { try SkinStarter.save(image, as: $0) } }
        }
        Button("从空白开始") { make { try SkinStore.save(Skin(name: $0), as: $0) } }
      } footer: {
        Text("也可以让电脑上的 AI 来做：打开「MCP」，告诉它想要什么样子。改动马上生效，不用重装 App。")
      }
    }
    .sheet(item: $request) { ImagePickingView(request: $0).ignoresSafeArea() }
    .onAppear {
      isVisible = true
      refresh()
    }
    .onDisappear { isVisible = false }
    .onReceive(NotificationCenter.default.publisher(for: AppearanceSignal.received)) { _ in if isVisible { refresh() } }
    .alert("删除这个皮肤？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
      Button("删除", role: .destructive) {
        if let id = removing { attempt { try SkinStore.remove(id) } }
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("里面的图片和设置都会删掉，不能恢复。")
    }
  }

  private func row(_ id: String?, _ title: String) -> some View {
    HStack {
      Button { attempt { try SkinStore.use(id) } } label: {
        HStack {
          Image(systemName: current == id ? "checkmark.circle.fill" : "circle").foregroundColor(current == id ? .accentColor : .secondary)
          Text(title).foregroundColor(.primary)
          Spacer()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      if let id = id { Button("编辑") { open(id) }.buttonStyle(.borderless) }
    }
  }

  private func make(_ body: @escaping (String) throws -> Void) {
    let id = SkinStore.newName()
    attempt {
      try body(id)
      try SkinStore.use(id)
    }
    if problem.isEmpty { open(id) }
  }

  private func attempt(_ body: () throws -> Void) {
    do {
      problem = ""
      try body()
    } catch { problem = error.localizedDescription }
    refresh()
  }

  private func refresh() {
    ids = SkinStore.list()
    current = SkinStore.current
    KeyFont.shared.refresh()
    version += 1
  }
}

/// 只给一张照片时，配一套看得清的半透明按键
@MainActor
enum SkinStarter {
  /// 键盘的宽除以高
  static let ratio: CGFloat = {
    guard let size = KeyboardSnapshot.image(dark: false)?.size, size.height > 0 else { return 1.45 }
    return size.width / size.height
  }()

  static func save(_ image: UIImage, as id: String) throws {
    var skin = Skin(name: id)
    var background = Skin.Background(), light = Skin.Colors(), dark = Skin.Colors()
    background.image = try SkinStore.add(image, to: id, name: "background", maxPixels: 1400)
    skin.background = background
    (light.key, light.keyPressed, light.functionKey, light.functionKeyPressed) = ("#FFFFFFB3", "#FFFFFFF2", "#FFFFFF73", "#FFFFFFD9")
    (light.text, light.functionText, light.plate) = ("#000000", "#000000", "#FFFFFFB3")
    (dark.key, dark.keyPressed, dark.functionKey, dark.functionKeyPressed) = ("#00000080", "#FFFFFF59", "#000000A6", "#FFFFFF40")
    (dark.text, dark.functionText, dark.plate) = ("#FFFFFF", "#FFFFFF", "#00000099")
    skin.colors = light
    skin.dark = dark
    try SkinStore.save(skin, as: id)
  }
}
