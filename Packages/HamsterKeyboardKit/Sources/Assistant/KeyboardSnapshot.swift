//
//  KeyboardSnapshot.swift
//
//  不弹出键盘，直接把现在的样子画成图：皮肤页的预览，和让 AI 看改完的效果。
//

import HamsterKit
import UIKit

@MainActor
public enum KeyboardSnapshot {
  public static func image(dark: Bool, width: CGFloat = 393) -> UIImage? {
    let keyboard = SnapshotKeyboard(nibName: nil, bundle: nil)
    keyboard.isDark = dark
    let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
    var image: UIImage?
    traits.performAsCurrent {
      keyboard.overrideUserInterfaceStyle = dark ? .dark : .light
      keyboard.loadViewIfNeeded()
      keyboard.prepareSnapshot()
      let view = keyboard.view!
      let height = view.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
      guard height > 50, height < 1000 else { return }
      view.frame = CGRect(x: 0, y: 0, width: width, height: height)
      // 按键的大小要排两遍才定下来
      for _ in 0 ..< 2 {
        view.setNeedsLayout()
        view.layoutIfNeeded()
      }
      let format = UIGraphicsImageRendererFormat()
      format.scale = 2
      image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        // 真机上键盘后面的灰底由系统画
        UIColor.keyboardBackdrop(dark: dark).setFill()
        context.fill(view.bounds)
        view.layer.render(in: context.cgContext)
      }
    }
    return image
  }
}

private final class SnapshotKeyboard: KeyboardInputViewController {
  var isDark = false

  override var hasFullAccess: Bool { false }

  /// 要画哪一种由调用的人定
  override func applyAppearanceMode() {}

  func prepareSnapshot() {
    keyboardContext.sync(with: self)
    keyboardContext.traitCollection = UITraitCollection(traitsFrom: [traitCollection, UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)])
    applySavedStyle()
    viewWillSetupKeyboard()
  }
}
