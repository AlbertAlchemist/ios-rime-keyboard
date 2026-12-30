//
//  AppearanceMode.swift
//
//  键盘的浅色和深色：跟着系统，或者一直用其中一种。App 里选，键盘里读。
//

import UIKit

public enum AppearanceMode: String, CaseIterable, Identifiable {
  case automatic, light, dark

  public var id: String { rawValue }

  public static var current: AppearanceMode {
    get { UserDefaults.hamster.string(forKey: "appearance.mode").flatMap(AppearanceMode.init) ?? .automatic }
    set { UserDefaults.hamster.set(newValue.rawValue, forKey: "appearance.mode") }
  }

  public var title: String {
    switch self {
    case .automatic: return "自动"
    case .light: return "浅色"
    case .dark: return "深色"
    }
  }

  public var symbol: String {
    switch self {
    case .automatic: return "circle.lefthalf.filled"
    case .light: return "sun.max"
    case .dark: return "moon"
    }
  }

  /// 跟着系统时是 nil
  public var isDark: Bool? { self == .automatic ? nil : self == .dark }

  public var style: UIUserInterfaceStyle {
    switch self {
    case .automatic: return .unspecified
    case .light: return .light
    case .dark: return .dark
    }
  }

  /// 选了固定的一种，就盖过系统给的
  public func applied(to traits: UITraitCollection) -> UITraitCollection {
    self == .automatic ? traits : UITraitCollection(traitsFrom: [traits, UITraitCollection(userInterfaceStyle: style)])
  }
}
