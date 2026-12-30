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
    title = rootView.model.skin.name ?? "皮肤"
    navigationItem.largeTitleDisplayMode = .never
    rootView.leave = { [weak self] in self?.navigationController?.popViewController(animated: true) }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class SkinEditor: ObservableObject {
  let id: String
  @Published var skin = Skin() { didSet { if skin != oldValue { saveSoon() } } }
  @Published private(set) var version = 0
  @Published var problem = ""
  /// 正在看、正在改的是深色还是浅色
  @Published var isDark = AppearanceMode.current.isDark ?? (UITraitCollection.current.userInterfaceStyle == .dark)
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

  /// 正好在等着存时删掉，别又写回来
  func remove() throws {
    saving?.cancel()
    try SkinStore.remove(id)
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
  var leave: () -> Void = {}
  @State private var sample = ""
  @State private var asksToRemove = false

  var body: some View {
    EditorPage(model: model) {
      Section {
        TextField("试打", text: $sample)
        HStack {
          Text("名称")
          TextField("名称", text: Binding(get: { model.skin.name ?? "" }, set: { model.skin.name = $0.isEmpty ? nil : $0 }))
            .multilineTextAlignment(.trailing)
        }
      }

      Section {
        NavigationLink("背景") { BackgroundPage(model: model) }
        NavigationLink("颜色") { ColorPage(model: model) }
        NavigationLink("按键") { ShapePage(model: model) }
        NavigationLink("单个键") { KeyListPage(model: model) }
        Picker("字体", selection: $model.skin.font) {
          Text("不指定").tag(String?.none)
          ForEach(fonts, id: \.self) { Text(KeyboardFonts.title($0)).tag(String?.some($0)) }
        }
        .pickerStyle(.menu)
        NavigationLink("手感") { FeelPage(model: model) }
      }
    }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Menu {
          Button(role: .destructive) { asksToRemove = true } label: { Label("删除皮肤", systemImage: "trash") }
        } label: { Image(systemName: "ellipsis.circle") }
          .accessibilityLabel("更多")
      }
    }
    .alert("删除这个皮肤？", isPresented: $asksToRemove) {
      Button("删除", role: .destructive) {
        do {
          try model.remove()
          leave()
        } catch { model.problem = error.localizedDescription }
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("里面的图片和设置都会删掉，不能恢复。")
    }
    .problemAlert("没能存上", $model.problem)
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
}

/// 每一页都一样：上面是键盘的样子，右上角切换深浅
private struct EditorPage<Content: View>: View {
  @ObservedObject var model: SkinEditor
  @ViewBuilder let content: () -> Content

  var body: some View {
    List {
      Section {
        if SkinStore.current == model.id {
          KeyboardPicture(version: model.version, dark: model.isDark)
        } else {
          Button("使用这个皮肤") {
            do {
              try SkinStore.use(model.id)
              model.objectWillChange.send()
            } catch { model.problem = error.localizedDescription }
          }
        }
      }
      content()
    }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button { model.isDark.toggle() } label: { Image(systemName: model.isDark ? "moon.fill" : "sun.max") }
          .accessibilityLabel(model.isDark ? "正在改深色" : "正在改浅色")
      }
    }
  }
}

// MARK: - 背景

private struct BackgroundPage: View {
  @ObservedObject var model: SkinEditor

  private var background: Binding<Skin.Background> {
    Binding(get: { model.skin.background ?? .init() }, set: { model.skin.background = $0 == .init() ? nil : $0 })
  }

  var body: some View {
    EditorPage(model: model) {
      Section {
        ImageRow(model: model, title: "图片", name: background.image, ratio: SkinStarter.ratio, prefix: "background", maxPixels: 1400)
        if background.wrappedValue.image != nil {
          ImageRow(model: model, title: "深色时的图片", name: background.imageDark, ratio: SkinStarter.ratio, prefix: "background-dark", maxPixels: 1400)
        }
      }
      if background.wrappedValue.image != nil {
        Section {
          ValueSlider(title: "浓淡", value: background.opacity, range: 0 ... 1, normal: 1)
          ValueSlider(title: "明暗", value: background.dim, range: -1 ... 1, normal: 0, symbols: ("sun.max", "moon"))
        }
      }
    }
    .navigationTitle("背景")
    .navigationBarTitleDisplayMode(.inline)
  }
}

// MARK: - 颜色

private struct ColorPage: View {
  @ObservedObject var model: SkinEditor

  private static let groups: [(String, [(String, WritableKeyPath<Skin.Colors, String?>)])] = [
    ("按键", [("字母键", \.key), ("功能键", \.functionKey), ("键上的字", \.text), ("功能键的字", \.functionText), ("划动的小字", \.swipeText), ("边框", \.border), ("阴影", \.shadow)]),
    ("按下时", [("字母键", \.keyPressed), ("功能键", \.functionKeyPressed), ("键上的字", \.textPressed), ("放大气泡", \.bubble), ("气泡里的字", \.bubbleText)]),
    ("候选栏", [("候选字", \.candidate), ("候选的注释", \.comment), ("第一个候选", \.firstCandidate), ("第一个候选的底", \.firstCandidateBackground), ("正在打的拼音", \.input), ("工具栏图标", \.toolbarIcon), ("衬底", \.plate)]),
    ("键盘", [("底色", \.background)]),
  ]

  var body: some View {
    EditorPage(model: model) {
      ForEach(Self.groups, id: \.0) { group in
        Section(group.0) {
          ForEach(group.1, id: \.0) { ColorRow(title: $0.0, hex: color($0.1), isDark: model.isDark) }
        }
      }
    }
    .navigationTitle(model.isDark ? "颜色（深色）" : "颜色（浅色）")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func color(_ path: WritableKeyPath<Skin.Colors, String?>) -> Binding<String?> {
    let isDark = model.isDark
    return Binding(get: { (isDark ? model.skin.dark : model.skin.colors)?[keyPath: path] }, set: { value in
      var colors = (isDark ? model.skin.dark : model.skin.colors) ?? .init()
      colors[keyPath: path] = value
      let result = colors == .init() ? nil : colors
      if isDark { model.skin.dark = result } else { model.skin.colors = result }
    })
  }
}

// MARK: - 按键

private struct ShapePage: View {
  @ObservedObject var model: SkinEditor

  private var images: Binding<Skin.KeyImages> {
    Binding(get: { model.skin.keyImages ?? .init() }, set: { model.skin.keyImages = $0 == .init() ? nil : $0 })
  }

  var body: some View {
    EditorPage(model: model) {
      Section {
        ValueSlider(title: "圆角", value: $model.skin.cornerRadius, range: 0 ... 24, normal: 8, symbols: ("square", "circle"))
        ValueSlider(title: "边框", value: $model.skin.borderWidth, range: 0 ... 4, normal: 0)
      }
      Section("图片") {
        ImageRow(model: model, title: "字母键", name: images.key, ratio: 0.8, prefix: "key", maxPixels: 400)
        ImageRow(model: model, title: "功能键", name: images.function, ratio: 1.1, prefix: "function", maxPixels: 400)
        ImageRow(model: model, title: "空格", name: images.space, ratio: 4, prefix: "space", maxPixels: 800)
        ImageRow(model: model, title: "按下时", name: images.pressed, ratio: 0.8, prefix: "pressed", maxPixels: 400)
      }
    }
    .navigationTitle("按键")
    .navigationBarTitleDisplayMode(.inline)
  }
}

// MARK: - 单个键

private struct KeyListPage: View {
  @ObservedObject var model: SkinEditor

  private static let titles: KeyValuePairs = ["space": "空格", "backspace": "删除", "shift": "上档", "return": "换行", "globe": "地球", "emoji": "表情", "dismiss": "收起", "tab": "Tab", "back": "返回"]
  private var names: [String] { (model.skin.keys ?? [:]).keys.sorted() }

  static func title(_ name: String) -> String { titles.first { $0.key == name }?.value ?? name.uppercased() }

  var body: some View {
    EditorPage(model: model) {
      Section {
        ForEach(names, id: \.self) { name in NavigationLink(Self.title(name)) { KeyPage(model: model, name: name) } }
        Menu {
          Menu("字母") {
            ForEach("abcdefghijklmnopqrstuvwxyz".map(String.init), id: \.self) { name in Button(name.uppercased()) { add(name) } }
          }
          ForEach(Array(Self.titles), id: \.key) { item in Button(item.value) { add(item.key) } }
        } label: { Label("添加", systemImage: "plus") }
      }
    }
    .navigationTitle("单个键")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func add(_ name: String) {
    guard model.skin.keys?[name] == nil else { return }
    model.skin.keys = (model.skin.keys ?? [:]).merging([name: .init()]) { old, _ in old }
  }
}

private struct KeyPage: View {
  @ObservedObject var model: SkinEditor
  let name: String
  @State private var asksToReset = false
  @Environment(\.dismiss) private var dismiss

  private var key: Binding<Skin.Key> {
    Binding(get: { model.skin.keys?[name] ?? .init() }, set: { if model.skin.keys?[name] != nil { model.skin.keys?[name] = $0 } })
  }

  var body: some View {
    EditorPage(model: model) {
      Section {
        ImageRow(model: model, title: "图片", name: key.image, ratio: name == "space" ? 4 : 0.8, prefix: "key-custom", maxPixels: name == "space" ? 800 : 400)
        ColorRow(title: "颜色", hex: key.color, isDark: model.isDark)
        ColorRow(title: "字的颜色", hex: key.textColor, isDark: model.isDark)
        Toggle("隐藏原来的字", isOn: Binding(get: { key.wrappedValue.hidesText ?? false }, set: { key.wrappedValue.hidesText = $0 ? true : nil }))
      }
      Section { Button("恢复这个键", role: .destructive) { asksToReset = true } }
    }
    .navigationTitle(KeyListPage.title(name))
    .navigationBarTitleDisplayMode(.inline)
    .confirmationDialog("恢复这个键？", isPresented: $asksToReset, titleVisibility: .visible) {
      Button("恢复", role: .destructive) {
        dismiss()
        model.skin.keys?[name] = nil
        if model.skin.keys?.isEmpty == true { model.skin.keys = nil }
      }
    }
  }
}

// MARK: - 手感

private struct FeelPage: View {
  @ObservedObject var model: SkinEditor
  private static let titles = ["none": "不震", "apple": "苹果键盘", "soft": "柔和", "light": "轻", "default": "干脆", "medium": "中", "heavy": "重", "custom": "自定"]

  private var haptics: Binding<Skin.Haptics> {
    Binding(get: { model.skin.haptics ?? .init() }, set: { model.skin.haptics = $0 == .init() ? nil : $0 })
  }

  var body: some View {
    List {
      Section("震动") {
        ChoiceRow(title: "不指定", isChosen: haptics.wrappedValue.style == nil) { haptics.wrappedValue.style = nil }
        ForEach(Skin.Haptics.styles, id: \.self) { style in
          ChoiceRow(title: Self.titles[style] ?? style, isChosen: haptics.wrappedValue.style == style) {
            haptics.wrappedValue.style = style
            haptics.wrappedValue.play()
          }
        }
        if let style = haptics.wrappedValue.style, ["apple", "custom"].contains(style) {
          ValueSlider(title: "强弱", value: haptics.intensity, range: 0 ... 1, normal: 1)
          if style == "custom" { ValueSlider(title: "清脆", value: haptics.sharpness, range: 0 ... 1, normal: 0.5) }
          Button("试一下") { haptics.wrappedValue.play() }
        }
      }
      Section {
        Picker("按键音", selection: $model.skin.sound) {
          Text("不指定").tag(Bool?.none)
          Text("开").tag(Bool?.some(true))
          Text("关").tag(Bool?.some(false))
        }
        .pickerStyle(.menu)
      }
    }
    .navigationTitle("手感")
    .navigationBarTitleDisplayMode(.inline)
  }
}

// MARK: - 小部件

/// 改过的才有「改回原样」
private struct ResetButton<Value>: View {
  let title: String
  @Binding var value: Value?

  var body: some View {
    if value != nil {
      Button { value = nil } label: { Image(systemName: "arrow.uturn.backward") }
        .buttonStyle(.borderless).accessibilityLabel("\(title)改回原样")
    }
  }
}

private struct ColorRow: View {
  let title: String
  @Binding var hex: String?
  let isDark: Bool

  var body: some View {
    HStack {
      ColorPicker(title, selection: Binding(
        get: { Color(Skin.color(hex) ?? (isDark ? UIColor(white: 0.4, alpha: 1) : .white)) },
        set: { hex = Skin.hex(UIColor($0)) }
      ))
      ResetButton(title: title, value: $hex)
    }
  }
}

private struct ValueSlider: View {
  let title: String
  @Binding var value: Double?
  let range: ClosedRange<Double>
  let normal: Double
  var symbols: (String, String)?

  var body: some View {
    HStack {
      Text(title).frame(minWidth: 44, alignment: .leading)
      Slider(value: Binding(get: { value ?? normal }, set: { value = ($0 * 100).rounded() / 100 }), in: range) {
        Text(title)
      } minimumValueLabel: {
        icon(symbols?.0)
      } maximumValueLabel: {
        icon(symbols?.1)
      }
      ResetButton(title: title, value: $value)
    }
  }

  @ViewBuilder private func icon(_ name: String?) -> some View {
    if let name = name { Image(systemName: name).font(.footnote).foregroundColor(.secondary) }
  }
}

private struct ImageRow: View {
  let model: SkinEditor
  let title: String
  @Binding var name: String?
  let ratio: CGFloat
  let prefix: String
  let maxPixels: CGFloat
  @State private var request: ImageRequest?

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      if let file = name {
        Menu {
          Button(action: pick) { Label("换一张", systemImage: "photo") }
          Button(role: .destructive) { name = nil } label: { Label("移除", systemImage: "trash") }
        } label: {
          if let picture = Skin.image(file, in: SkinStore.folder(model.id), maxPixels: 160) {
            Image(uiImage: picture).resizable().scaledToFit().frame(height: 34).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
          } else {
            Image(systemName: "photo")
          }
        }
        .accessibilityLabel("\(title)：换或移除")
      } else {
        Button(action: pick) { Image(systemName: "plus.circle.fill").font(.title3) }.buttonStyle(.borderless).accessibilityLabel("给\(title)选图")
      }
    }
    .frame(minHeight: 34)
    .sheet(item: $request) { ImagePickingView(request: $0).ignoresSafeArea() }
  }

  private func pick() {
    request = ImageRequest(ratio: ratio) { image in
      if let file = model.add(image, prefix, maxPixels: maxPixels) { name = file }
    }
  }
}
