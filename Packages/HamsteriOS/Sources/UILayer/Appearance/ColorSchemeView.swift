//
//  ColorSchemeView.swift
//
//  键盘配色：方案文件里带的那些颜色，浅色和深色各选一套。
//

import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit

final class ColorSchemeViewController: UIHostingController<ColorSchemeView> {
  init() {
    super.init(rootView: ColorSchemeView())
    title = "键盘配色"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

enum KeyboardColors {
  private static var app: HamsterAppDependencyContainer { .shared }

  static var isOn: Bool {
    get { app.configuration.keyboard?.enableColorSchema ?? false }
    set {
      app.configuration.keyboard?.enableColorSchema = newValue
      app.applicationConfiguration.keyboard?.enableColorSchema = newValue
    }
  }

  static func name(dark: Bool) -> String {
    (dark ? app.configuration.keyboard?.useColorSchemaForDark : app.configuration.keyboard?.useColorSchemaForLight) ?? ""
  }

  static func choose(_ name: String, dark: Bool) {
    if dark {
      app.configuration.keyboard?.useColorSchemaForDark = name
      app.applicationConfiguration.keyboard?.useColorSchemaForDark = name
    } else {
      app.configuration.keyboard?.useColorSchemaForLight = name
      app.applicationConfiguration.keyboard?.useColorSchemaForLight = name
    }
  }

  static func list(dark: Bool) -> [HamsterKeyboardColor] {
    (app.configuration.keyboard?.colorSchemas ?? []).sorted().map { HamsterKeyboardColor(colorSchema: $0, userInterfaceStyle: dark ? .dark : .light) }
  }

  static func title(dark: Bool) -> String {
    let name = Self.name(dark: dark)
    return list(dark: dark).first { $0.schemaName == name }?.name ?? name
  }
}

struct ColorSchemeView: View {
  @State private var isOn = KeyboardColors.isOn
  @State private var version = 0

  var body: some View {
    List {
      Section { KeyboardPicture(version: version) }
      Section {
        Toggle("使用配色", isOn: $isOn)
          .onChange(of: isOn) {
            KeyboardColors.isOn = $0
            redraw()
          }
        if isOn {
          ForEach([false, true], id: \.self) { dark in
            ValueLink(dark ? "深色时" : "浅色时", value: KeyboardColors.title(dark: dark)) { ColorListView(isDark: dark, changed: redraw) }
          }
        }
      }
    }
  }

  /// 设置是在后台存进共享文件的，存好了再通知
  private func redraw() {
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 300_000_000)
      version += 1
      AppearanceSignal.post()
    }
  }
}

struct ColorListView: View {
  let isDark: Bool
  let changed: () -> Void
  @State private var chosen = ""
  @State private var colors: [HamsterKeyboardColor] = []

  var body: some View {
    List {
      ForEach(colors, id: \.schemaName) { color in
        Button {
          chosen = color.schemaName
          KeyboardColors.choose(color.schemaName, dark: isDark)
          changed()
        } label: { row(color) }
          .accessibilityAddTraits(chosen == color.schemaName ? .isSelected : [])
      }
    }
    .navigationTitle(isDark ? "深色时" : "浅色时")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      chosen = KeyboardColors.name(dark: isDark)
      colors = KeyboardColors.list(dark: isDark)
    }
  }

  private func row(_ color: HamsterKeyboardColor) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.accentColor).opacity(chosen == color.schemaName ? 1 : 0).accessibilityHidden(true)
      Text(color.name.isEmpty ? color.schemaName : color.name).foregroundColor(.primary)
      Spacer()
      HStack(spacing: 6) {
        Text("配色").foregroundColor(Color(color.hilitedCandidateTextColor))
        Text("候选").foregroundColor(Color(color.candidateTextColor))
      }
      .font(.footnote)
      .padding(.horizontal, 10).padding(.vertical, 5)
      .background(Color(backdrop(color)), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
      .accessibilityHidden(true)
    }
    .contentShape(Rectangle())
  }

  /// 不带底色的配色露的是系统键盘的灰底，字是白的就配深色那种
  private func backdrop(_ color: HamsterKeyboardColor) -> UIColor {
    guard color.backColor.cgColor.alpha < 0.1 else { return color.backColor }
    var white: CGFloat = 0
    color.candidateTextColor.getWhite(&white, alpha: nil)
    return UIColor(white: white > 0.5 ? 0.17 : 0.84, alpha: 1)
  }
}
