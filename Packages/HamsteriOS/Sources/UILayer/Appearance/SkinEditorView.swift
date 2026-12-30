//
//  SkinEditorView.swift
//
//  细调一个皮肤。改完马上存，正开着的键盘跟着变；AI 同时在改时，这里也会跟着变。
//

import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit

final class SkinEditorViewController: UIHostingController<SkinEditorView> {
  init(id: String) {
    super.init(rootView: SkinEditorView(model: SkinEditor(id: id)))
    title = "编辑皮肤"
    navigationItem.largeTitleDisplayMode = .never
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class SkinEditor: ObservableObject {
  let id: String
  @Published var skin = Skin() { didSet { if skin != oldValue { saveSoon() } } }
  @Published private(set) var version = 0
  @Published private(set) var problem = ""
  private var text = ""

  init(id: String) {
    self.id = id
    reload()
  }

  /// 文件被别处改过才重读
  func reload() {
    guard let new = try? SkinStore.text(id), new != text, let skin = try? Skin.parse(new) else { return }
    text = new
    self.skin = skin
    version += 1
  }

  private var saving: Task<Void, Never>?

  /// 拖颜色和滑块时一秒变几十次，停一下再存
  private func saveSoon() {
    saving?.cancel()
    saving = Task {
      try? await Task.sleep(nanoseconds: 150_000_000)
      if !Task.isCancelled { save() }
    }
  }

  private func save() {
    do {
      let new = try skin.yaml()
      guard new != text, try Skin.parse(text) != skin else { return }
      text = new
      problem = ""
      try SkinStore.save(new, as: id)
      version += 1
    } catch { problem = error.localizedDescription }
  }

  func add(_ image: UIImage, _ name: String, maxPixels: CGFloat) -> String? {
    do { return try SkinStore.add(image, to: id, name: name, maxPixels: maxPixels) } catch {
      problem = error.localizedDescription
      return nil
    }
  }
}

struct SkinEditorView: View {
  @ObservedObject var model: SkinEditor
  @State private var request: ImageRequest?
  @State private var editsDark = false
  @State private var sample = ""

  private typealias ColorPath = WritableKeyPath<Skin.Colors, String?>
  private static let mainColors: [(String, WritableKeyPath<Skin.Colors, String?>)] = [
    ("字母键", \.key), ("功能键", \.functionKey), ("键上的字", \.text), ("功能键的字", \.functionText), ("候选字", \.candidate), ("底色", \.background),
  ]
  private static let otherColors: [(String, WritableKeyPath<Skin.Colors, String?>)] = [
    ("字母键按下", \.keyPressed), ("功能键按下", \.functionKeyPressed), ("按下时的字", \.textPressed), ("划动的小字", \.swipeText), ("边框", \.border), ("阴影", \.shadow),
    ("候选栏衬底", \.plate), ("工具栏图标", \.toolbarIcon), ("正在打的拼音", \.input), ("候选的注释", \.comment), ("第一个候选", \.firstCandidate), ("第一个候选的底", \.firstCandidateBackground),
    ("放大气泡", \.bubble), ("气泡里的字", \.bubbleText),
  ]
  private static let keyTitles: KeyValuePairs = ["space": "空格", "backspace": "删除", "shift": "上档", "return": "换行", "globe": "地球", "emoji": "表情", "dismiss": "收起", "tab": "Tab", "back": "返回"]
  private static let hapticTitles = ["none": "不震", "apple": "苹果键盘", "soft": "柔和", "light": "轻", "default": "干脆", "medium": "中", "heavy": "重", "custom": "自己调"]

  var body: some View {
    Form {
      Section {
        if SkinStore.current == model.id {
          KeyboardPicture(version: model.version)
        } else {
          Button("用上这个皮肤") { try? SkinStore.use(model.id); model.objectWillChange.send() }
        }
        TextField("点这里弹出键盘，边改边看", text: $sample)
        TextField("名字", text: Binding(get: { model.skin.name ?? "" }, set: { model.skin.name = $0.isEmpty ? nil : $0 }))
        if !model.problem.isEmpty { Text(model.problem).font(.footnote).foregroundColor(.red) }
      }

      backgroundSection
      colorSection
      shapeSection
      keySection
      feelSection

      Section {
        Picker("按键字体", selection: $model.skin.font) {
          Text("不指定").tag(String?.none)
          ForEach(fonts, id: \.self) { Text(KeyboardFonts.title($0)).tag(String?.some($0)) }
        }
      } footer: {
        Text("在「按键字体」页自己选过的，以那里为准。\n\n文件在共享文件夹的 Skins/\(model.id) 里，工具栏、按键布局、划动也能写进皮肤，这些让 AI 用 MCP 改比较方便。")
      }
    }
    .sheet(item: $request) { ImagePickingView(request: $0).ignoresSafeArea() }
    .onAppear { model.reload() }
    .onChange(of: model.skin.font) { if let id = $0 { KeyFont.shared.download(id) } }
    .onReceive(NotificationCenter.default.publisher(for: AppearanceSignal.received)) { _ in
      model.reload()
      KeyFont.shared.refresh()
    }
  }

  private var fonts: [String] {
    var ids = KeyboardFonts.builtIn + KeyboardFonts.imported().map(\.id)
    for id in [model.skin.font, KeyboardFonts.selected].compactMap({ $0 }) where !ids.contains(id) { ids.append(id) }
    return ids
  }

  // MARK: - 背景

  private var background: Binding<Skin.Background> {
    Binding(get: { model.skin.background ?? .init() }, set: { model.skin.background = $0 == .init() ? nil : $0 })
  }

  private var backgroundSection: some View {
    Section("背景图") {
      image("图片", background.image, ratio: SkinStarter.ratio, name: "background", maxPixels: 1400)
      if background.wrappedValue.image != nil {
        image("深色模式另用一张", background.imageDark, ratio: SkinStarter.ratio, name: "background-dark", maxPixels: 1400)
        slider("图片浓淡", background.opacity, 0 ... 1, normal: 1)
        slider("变亮 ↔ 变暗", background.dim, -1 ... 1, normal: 0)
      }
    }
  }

  // MARK: - 颜色

  private var colorSection: some View {
    Section {
      Picker("颜色", selection: $editsDark) {
        Text("浅色").tag(false)
        Text("深色").tag(true)
      }
      .pickerStyle(.segmented)
      ForEach(Self.mainColors, id: \.0) { colorRow($0.0, color($0.1)) }
      DisclosureGroup("更多颜色") {
        ForEach(Self.otherColors, id: \.0) { colorRow($0.0, color($0.1)) }
      }
    } header: {
      Text("颜色")
    } footer: {
      Text("深色里没设的，用浅色的；都没设就是原版。每种颜色都可以调透明度。")
    }
  }

  private func color(_ path: WritableKeyPath<Skin.Colors, String?>) -> Binding<String?> {
    let isDark = editsDark
    return Binding(get: { (isDark ? model.skin.dark : model.skin.colors)?[keyPath: path] }, set: { value in
      var colors = (isDark ? model.skin.dark : model.skin.colors) ?? .init()
      colors[keyPath: path] = value
      let result = colors == .init() ? nil : colors
      if isDark { model.skin.dark = result } else { model.skin.colors = result }
    })
  }

  private func colorRow(_ title: String, _ hex: Binding<String?>) -> some View {
    HStack {
      ColorPicker(title, selection: Binding(
        get: { Color(Skin.color(hex.wrappedValue) ?? (editsDark ? UIColor(white: 0.4, alpha: 1) : .white)) },
        set: { hex.wrappedValue = Skin.hex(UIColor($0)) }
      ))
      if hex.wrappedValue != nil {
        Button { hex.wrappedValue = nil } label: { Image(systemName: "arrow.uturn.backward") }
          .buttonStyle(.borderless).accessibilityLabel("\(title)改回原样")
      }
    }
  }

  // MARK: - 形状和图片

  private var keyImages: Binding<Skin.KeyImages> {
    Binding(get: { model.skin.keyImages ?? .init() }, set: { model.skin.keyImages = $0 == .init() ? nil : $0 })
  }

  private var shapeSection: some View {
    Section {
      slider("圆角", $model.skin.cornerRadius, 0 ... 24, normal: 8)
      slider("边框粗细", $model.skin.borderWidth, 0 ... 4, normal: 0)
      image("字母键的图片", keyImages.key, ratio: 0.8, name: "key", maxPixels: 400)
      image("功能键的图片", keyImages.function, ratio: 1.1, name: "function", maxPixels: 400)
      image("空格的图片", keyImages.space, ratio: 4, name: "space", maxPixels: 800)
      image("按下时的图片", keyImages.pressed, ratio: 0.8, name: "pressed", maxPixels: 400)
    } header: {
      Text("按键")
    }
  }

  private var keySection: some View {
    Section {
      ForEach((model.skin.keys ?? [:]).keys.sorted(), id: \.self) { name in
        DisclosureGroup(keyTitle(name)) {
          image("图片", key(name).image, ratio: name == "space" ? 4 : 0.8, name: "key-custom", maxPixels: name == "space" ? 800 : 400)
          colorRow("颜色", key(name).color)
          colorRow("字的颜色", key(name).textColor)
          Toggle("不显示原来的字", isOn: Binding(get: { key(name).wrappedValue.hidesText ?? false }, set: { key(name).wrappedValue.hidesText = $0 ? true : nil }))
          Button("恢复这个键", role: .destructive) {
            model.skin.keys?[name] = nil
            if model.skin.keys?.isEmpty == true { model.skin.keys = nil }
          }
        }
      }
      Menu("单独改一个键") {
        Menu("字母") {
          ForEach("abcdefghijklmnopqrstuvwxyz".map(String.init), id: \.self) { name in Button(name.uppercased()) { add(name) } }
        }
        ForEach(Array(Self.keyTitles), id: \.key) { item in Button(item.value) { add(item.key) } }
      }
    } header: {
      Text("单个键")
    }
  }

  private func keyTitle(_ name: String) -> String { Self.keyTitles.first { $0.key == name }?.value ?? name.uppercased() }

  private func key(_ name: String) -> Binding<Skin.Key> {
    Binding(get: { model.skin.keys?[name] ?? .init() }, set: { model.skin.keys?[name] = $0 })
  }

  private func add(_ name: String) {
    guard model.skin.keys?[name] == nil else { return }
    model.skin.keys = (model.skin.keys ?? [:]).merging([name: .init()]) { old, _ in old }
  }

  // MARK: - 手感

  private var haptics: Binding<Skin.Haptics> {
    Binding(get: { model.skin.haptics ?? .init() }, set: { model.skin.haptics = $0 == .init() ? nil : $0 })
  }

  private var feelSection: some View {
    Section {
      Picker("震动", selection: haptics.style) {
        Text("按 App 里的设置").tag(String?.none)
        ForEach(Skin.Haptics.styles, id: \.self) { Text(Self.hapticTitles[$0] ?? $0).tag(String?.some($0)) }
      }
      if let style = haptics.wrappedValue.style, ["apple", "custom"].contains(style) {
        slider("强弱", haptics.intensity, 0 ... 1, normal: 1)
        if style == "custom" { slider("沉闷 ↔ 清脆", haptics.sharpness, 0 ... 1, normal: 0.5) }
      }
      if haptics.wrappedValue.style != nil { Button("震一下试试") { haptics.wrappedValue.play() } }
      Picker("按键音", selection: $model.skin.sound) {
        Text("按 App 里的设置").tag(Bool?.none)
        Text("开").tag(Bool?.some(true))
        Text("关").tag(Bool?.some(false))
      }
    } header: {
      Text("手感")
    }
  }

  // MARK: - 小部件

  private func slider(_ title: String, _ value: Binding<Double?>, _ range: ClosedRange<Double>, normal: Double) -> some View {
    HStack {
      Text(title).frame(width: 110, alignment: .leading)
      Slider(value: Binding(get: { value.wrappedValue ?? normal }, set: { value.wrappedValue = ($0 * 100).rounded() / 100 }), in: range).accessibilityLabel(title)
      Button { value.wrappedValue = nil } label: { Image(systemName: "arrow.uturn.backward") }
        .buttonStyle(.borderless).opacity(value.wrappedValue == nil ? 0 : 1).disabled(value.wrappedValue == nil).accessibilityLabel("\(title)改回原样")
    }
  }

  private func image(_ title: String, _ name: Binding<String?>, ratio: CGFloat, name prefix: String, maxPixels: CGFloat) -> some View {
    HStack {
      Text(title)
      Spacer()
      if let file = name.wrappedValue {
        if let picture = Skin.image(file, in: SkinStore.folder(model.id), maxPixels: 160) {
          Image(uiImage: picture).resizable().scaledToFit().frame(height: 34).clipShape(RoundedRectangle(cornerRadius: 5))
        }
        Button("去掉") { name.wrappedValue = nil }.buttonStyle(.borderless).foregroundColor(.red)
      }
      Button(name.wrappedValue == nil ? "选图" : "换") {
        request = ImageRequest(ratio: ratio) { image in
          if let file = model.add(image, prefix, maxPixels: maxPixels) { name.wrappedValue = file }
        }
      }
      .buttonStyle(.borderless)
    }
  }
}
