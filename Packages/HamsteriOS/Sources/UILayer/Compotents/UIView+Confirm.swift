//
//  UIView+Confirm.swift
//

import HamsterUIKit
import UIKit

extension UIView {
  /// 在自己所在的页面上问一句，点了红色按钮才执行
  func confirm(_ title: String, message: String, action: String, perform: @escaping () -> Void) {
    let page = sequence(first: self as UIResponder, next: { $0.next }).first(where: { $0 is NibLessViewController })
    (page as? NibLessViewController)?.alertConfirm(alertTitle: title, message: message, confirmTitle: action, confirmCallback: perform)
  }
}
