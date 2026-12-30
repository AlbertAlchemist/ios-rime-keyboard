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

struct SkinListView: View {
  var open: (String) -> Void = { _ in }
  @State private var ids = SkinStore.list()
  @State private var current = SkinStore.current
  @State private var mode = AppearanceMode.current
  @State private var version = 0
  @State private var isVisible = false
  @State private var request: ImageRequest?
  @State private var removing: String?
  @State private var problem = ""
  @State private var sample = ""

  var body: some View {
    List {
      Section { KeyboardPicture(version: version) }

      Section {
        TextField("试打", text: $sample)
        Picker("外观", selection: $mode) {
          ForEach(AppearanceMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.menu)
        .onChange(of: mode) {
          guard $0 != AppearanceMode.current else { return }
          AppearanceMode.current = $0
          version += 1
          AppearanceSignal.post()
        }
      }

      Section {
        ChoiceRow(title: "原版", isChosen: current == nil) { attempt { try SkinStore.use(nil) } }
        ForEach(ids, id: \.self) { id in
          ChoiceRow(title: (try? SkinStore.load(id).name) ?? id, isChosen: current == id, info: { open(id) }) { attempt { try SkinStore.use(id) } }
            .swipeActions { Button("删除", role: .destructive) { removing = id } }
        }
      }

      Section { PageRow(title: "键盘配色", value: KeyboardColors.isOn ? "开" : "关", page: .colorSchema) }
    }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Menu {
          Button {
            request = ImageRequest(ratio: SkinStarter.ratio) { image in make { try SkinStarter.save(image, as: $0) } }
          } label: { Label("用照片做", systemImage: "photo") }
          Button { make { try SkinStore.save(Skin(name: $0), as: $0) } } label: { Label("从空白开始", systemImage: "square.dashed") }
        } label: { Image(systemName: "plus") }
          .accessibilityLabel("新皮肤")
      }
    }
    .sheet(item: $request) { ImagePickingView(request: $0).ignoresSafeArea() }
    .onAppear {
      isVisible = true
      refresh()
    }
    .onDisappear { isVisible = false }
    .onReceive(NotificationCenter.default.publisher(for: AppearanceSignal.received)) { _ in if isVisible { refresh() } }
    .problemAlert("没能完成", $problem)
    .alert("删除这个皮肤？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
      Button("删除", role: .destructive) {
        if let id = removing { attempt { try SkinStore.remove(id) } }
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("里面的图片和设置都会删掉，不能恢复。")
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
    mode = AppearanceMode.current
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
