//
//  SettingsStyle.swift
//
//  设置页共用的小部件：彩色图标、能点进去的行、打勾的行、键盘预览。
//

import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit

extension UIImage {
  /// 和系统「设置」一样的图标：彩色圆角方块，白色符号
  static func settingsIcon(_ symbol: String, _ color: UIColor) -> UIImage {
    let size = CGSize(width: 29, height: 29)
    return UIGraphicsImageRenderer(size: size).image { _ in
      color.setFill()
      UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6.5).fill()
      let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
      guard let picture = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
      // 宽的符号缩到放得下
      let ratio = min(1, 21 / max(picture.size.width, picture.size.height))
      let width = picture.size.width * ratio, height = picture.size.height * ratio
      picture.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
    }
    .withRenderingMode(.alwaysOriginal)
  }
}

extension SettingsSubView {
  /// 在现在这一页上面打开，返回时还回到这里
  func push() { HamsterAppDependencyContainer.shared.mainViewModel.pushSubject.send(self) }
}

/// 点了打开一个 UIKit 页面，样子和 NavigationLink 一样
struct PageRow: View {
  let title: String
  var value = ""
  let page: SettingsSubView

  var body: some View {
    Button { page.push() } label: {
      HStack {
        Text(title).foregroundColor(.primary)
        Spacer()
        Text(value).foregroundColor(.secondary)
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Color(.tertiaryLabel))
      }
      .contentShape(Rectangle())
    }
  }
}

/// NavigationLink 右边带一个现在的值
struct ValueLink<Destination: View>: View {
  let title: String
  let value: String
  @ViewBuilder let destination: () -> Destination

  init(_ title: String, value: String = "", @ViewBuilder destination: @escaping () -> Destination) {
    self.title = title
    self.value = value
    self.destination = destination
  }

  var body: some View {
    NavigationLink(destination: destination) {
      HStack {
        Text(title)
        Spacer()
        Text(value).foregroundColor(.secondary).lineLimit(1)
      }
    }
  }
}

/// 几个里选一个：选中的左边打勾。右边可以再放一个「i」进去细调
struct ChoiceRow: View {
  let title: String
  let isChosen: Bool
  var info: (() -> Void)?
  let choose: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Button(action: choose) {
        HStack(spacing: 12) {
          Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.accentColor).opacity(isChosen ? 1 : 0).accessibilityHidden(true)
          Text(title).foregroundColor(.primary)
          Spacer()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .accessibilityAddTraits(isChosen ? .isSelected : [])
      if let info = info {
        Button(action: info) { Image(systemName: "info.circle").font(.title3) }
          .buttonStyle(.borderless).accessibilityLabel("设置\(title)")
      }
    }
  }
}

/// 键盘现在的样子
struct KeyboardPicture: View {
  /// 变了就重画
  var version: Int
  /// 不写就按「外观」的设置
  var dark: Bool?
  @Environment(\.colorScheme) private var colorScheme
  @State private var image: UIImage?

  private var isDark: Bool { dark ?? AppearanceMode.current.isDark ?? (colorScheme == .dark) }

  var body: some View {
    ZStack {
      if let image = image {
        Image(uiImage: image).resizable().scaledToFit()
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          .accessibilityLabel("键盘现在的样子")
      } else {
        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
      }
    }
    .listRowInsets(EdgeInsets())
    .listRowBackground(Color.clear)
    .task(id: "\(version)\(isDark)") {
      // 连着改的时候只画最后一次
      if image != nil { try? await Task.sleep(nanoseconds: 250_000_000) }
      if !Task.isCancelled { image = KeyboardSnapshot.image(dark: isDark) }
    }
  }
}

extension View {
  /// 出错时弹一下，不占页面
  func problemAlert(_ title: String, _ problem: Binding<String>) -> some View {
    alert(title, isPresented: Binding(get: { !problem.wrappedValue.isEmpty }, set: { if !$0 { problem.wrappedValue = "" } })) {
      Button("好") {}
    } message: {
      Text(problem.wrappedValue)
    }
  }
}
