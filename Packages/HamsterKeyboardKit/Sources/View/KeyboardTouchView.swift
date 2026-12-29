//
//  KeyboardTouchView.swift
//
//
//  Created by morse on 2023/8/17.
//

import HamsterKit
import HamsterUIKit
import OSLog
import UIKit

/**
 按键触控处理

 注意：需要将所有按键添加至此 view 中，作为此 view 的 subview
 */
public class KeyboardTouchView: NibLessView {
  // MARK: - Initializations

  enum ButtonEvent {
    case press
    case drag
    case release
    case cancel
  }

  /// UITouch 所属的按键
  private var touchOnButton: [UITouch: UIView] = [:]

  /// 按下时可以改判给旁边的键。参数：落点、最近的键、还按着没松开的键
  var reassign: ((CGPoint, KeyboardButton, [KeyboardButton]) -> KeyboardButton)?

  /// 直接在按键上手写。没有设置的键盘只打字
  var handwriting: Handwriting?
  /// 可能是手写第一笔的手指，和它划过的点
  private var traces: [UITouch: [InkPoint]] = [:]
  private var inkTouch: UITouch?
  /// 写字途中按在功能键上，没划动就算按键
  private var inkButton: KeyboardButton?
  private var lastPress: TimeInterval = -1
  private let inkLayer = InkLayer()

  override init(frame: CGRect) {
    super.init(frame: frame)

    self.isMultipleTouchEnabled = true
    self.isUserInteractionEnabled = true
  }

  // MARK: - Touch 处理

  /**
   只有 button 类型的触控响应指定为自己
   */
  override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if self.isHidden || self.alpha < 0.01 || !self.isUserInteractionEnabled {
      return nil
    }
    guard bounds.contains(point) else { return nil }

    if let view = findNearestView(point) {
      if let button = view as? KeyboardButton {
        if button.item.action == .nextKeyboard {
          return button
        }
        return self
      }
    }
    return super.hitTest(point, with: event)
  }

  override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    // 同一批到达的触点按先后处理，字母顺序才不会乱
    for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
      // 返回 touch 在给定视图坐标系中的当前位置。
      let point = touch.location(in: self)
      if let handwriting = handwriting, handwriting.isWriting {
        // 正在写字：接下来落下的都是笔画，点也算
        guard inkTouch == nil else { continue }
        inkTouch = touch
        inkButton = (findNearestView(point) as? KeyboardButton).flatMap { $0.isLetter ? nil : $0 }
        handwriting.beginStroke(points(of: touch, event))
        continue
      }
      guard var button = findNearestView(point) else { continue }
      if let key = button as? KeyboardButton, let reassign = reassign {
        let chosen = reassign(point, key, touchOnButton.values.compactMap { $0 as? KeyboardButton })
        button = chosen
      }
      // 一根手指偶尔会被识别成同时落下的两个触点，只算一次
      if let began = (button as? KeyboardButton)?.touchBeginTimestamp, touchOnButton.values.contains(button),
         touch.timestamp - began < Self.duplicateInterval { continue }

      // 还没松开的旧按键先上屏，再按新的。两次是同一个键（如 nn）也一样，否则会少一个字母
      for (otherTouch, otherButton) in touchOnButton {
        touchOnButton[otherTouch] = nil
        self.handleButtonEvent(otherButton, buttonEvent: .release, touch: otherTouch, event: event)
      }
      touchOnButton[touch] = button
      if let handwriting = handwriting {
        handwriting.settle(isDeleting: (button as? KeyboardButton)?.item.action == .backspace)
        if (button as? KeyboardButton)?.isLetter == true, handwriting.mayStart(at: touch.timestamp, lastPress: lastPress) {
          traces[touch] = points(of: touch, event)
        }
        lastPress = touch.timestamp
      }

      self.handleButtonEvent(button, buttonEvent: .press, touch: touch, event: event)
    }
  }

  override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches {
      if touch === inkTouch {
        handwriting?.extendStroke(points(of: touch, event))
        continue
      }
      if startsWriting(touch, event) { continue }
      // let point = touch.location(in: self)
      // guard let newView = self.findNearestView(point) else { continue }
      let oldView = self.touchOnButton[touch]
      if let oldView = oldView {
        self.handleButtonEvent(oldView, buttonEvent: .drag, touch: touch, event: event)
      }

      // TODO: 其他滑动处理
//      if oldView == newView {
//        self.handleButtonEvent(newView, event: .drag, touch: touch)
//        continue
//      }
//
//      _ = touchOwnership(touch, button: newView)
//      self.handleButtonEvent(newView, event: .drag, touch: touch)

//      if touchOwnership(touch, button: newView) {
//        self.handleButtonEvent(newView, event: .press, touch: touch)
//      } else {
//      }
    }
  }

  override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches {
      if touch === inkTouch {
        endInk()
        continue
      }
      if let trace = traces.removeValue(forKey: touch) {
        handwriting?.noteTap(trace + points(of: touch, event))
      }
      guard let view = self.touchOnButton[touch] else { continue }
      self.handleButtonEvent(view, buttonEvent: .release, touch: touch, event: event)
      self.touchOnButton[touch] = nil
    }
  }

  override public func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    for touch in touches {
      traces[touch] = nil
      if touch === inkTouch {
        inkButton = nil
        endInk()
        continue
      }
      guard let view = self.touchOnButton[touch] else { continue }
      self.handleButtonEvent(view, buttonEvent: .release, touch: touch, event: event)
      self.touchOnButton[touch] = nil
    }
  }

  // MARK: - 直接手写

  private func points(of touch: UITouch, _ event: UIEvent?) -> [InkPoint] {
    (event?.coalescedTouches(for: touch) ?? [touch]).map { InkPoint(location: $0.location(in: self), time: $0.timestamp) }
  }

  /// 划得够长，就把这次按键收回，改成手写
  private func startsWriting(_ touch: UITouch, _ event: UIEvent?) -> Bool {
    guard let handwriting = handwriting, let old = traces[touch], let button = touchOnButton[touch] as? KeyboardButton else { return false }
    let trace = old + points(of: touch, event)
    traces[touch] = trace
    guard let first = trace.first, let last = trace.last else { return false }
    let dx = last.location.x - first.location.x, dy = last.location.y - first.location.y
    if button.longPressDate != nil {
      // 停在键上不动，已经弹出长按菜单了，之后的滑动是在选菜单
      if last.time - first.time > button.longPressDelay {
        traces[touch] = nil
        return false
      }
      if hypot(dx, dy) > 12 { button.longPressDate = nil }
    }
    let direction = KeyboardButton.SwipeDirection.direction(distanceX: dx, distanceY: dy, tangentThreshold: 0.577)
    let isSwipe = direction.map(button.hasSwipe) ?? false
    guard touchOnButton.count == 1, InkRule.isWriting(trace, isSwipe: isSwipe, isUp: dy < 0) else { return false }

    traces = [:]
    touchOnButton[touch] = nil
    handleButtonEvent(button, buttonEvent: .cancel, touch: touch, event: event)
    inkTouch = touch
    inkButton = nil
    handwriting.onInk = { [weak self] in self?.showInk($0) }
    handwriting.start(trace)
    return true
  }

  private func endInk() {
    inkTouch = nil
    let button = inkButton
    inkButton = nil
    guard let handwriting = handwriting else { return }
    guard let button = button, handwriting.lastStrokeIsDot else { return handwriting.endStroke() }
    handwriting.dropLastStroke()
    if button.item.action == .backspace {
      // 写错了，按删除就不要这个字
      handwriting.discard()
    } else {
      handwriting.finish {
        button.pressAction()
        button.releaseAction()
      }
    }
  }

  private func showInk(_ strokes: [[InkPoint]]) {
    if inkLayer.superlayer == nil { layer.addSublayer(inkLayer) }
    inkLayer.show(strokes, in: bounds, traits: traitCollection)
  }

  #if DEBUG
  func write(_ strokes: [[InkPoint]], finished: Bool) {
    guard let handwriting = handwriting, let first = strokes.first else { return }
    handwriting.onInk = { [weak self] in self?.showInk($0) }
    handwriting.start(first)
    strokes.dropFirst().forEach { handwriting.beginStroke($0) }
    if finished { handwriting.endStroke() }
  }
  #endif

  /// 同一个键上间隔比这还短的两次按下，人手做不到，是同一根手指
  private static let duplicateInterval: TimeInterval = 0.03

  /// 按键触控处理
  func handleButtonEvent(_ view: UIView, buttonEvent: ButtonEvent, touch: UITouch, event: UIEvent?) {
    guard let button = view as? KeyboardButton else { return }
    switch buttonEvent {
    case .press:
      button.isHighlighted = true
      button.tryHandlePress(touch, event: event)
    case .drag:
      button.isHighlighted = true
      button.tryHandleDrag(touch, event: event)
    case .release:
      button.isHighlighted = false
      button.tryHandleRelease(touch, event: event)
    case .cancel:
      button.isHighlighted = false
      button.tryHandleCancel()
    }
  }

  /// 查找触控点最近的按键
  /// O(N): N 表示按键数量
  func findNearestView(_ point: CGPoint) -> UIView? {
    guard bounds.contains(point) else { return nil }

    var closest: (UIView, CGFloat)?

    for anyView in subviews {
      let view = anyView
      let distance = view.frame.distance(point)

      if closest != nil {
        if distance < closest!.1 {
          closest = (view, distance)
        }
      } else {
        closest = (view, distance)
      }
    }

    if closest != nil {
      return closest!.0
    } else {
      return nil
    }
  }
}

extension KeyboardButton {
  var isLetter: Bool {
    if case .character = item.action { return true }
    return false
  }
}

private extension CGRect {
  /// 距离 point 的直线距离
  /// http://stackoverflow.com/questions/3552108/finding-closest-object-to-cgpoint
  func distance(_ point: CGPoint) -> CGFloat {
    guard !contains(point) else { return 0 }

    var closest = origin

    if origin.x + size.width < point.x {
      closest.x += size.width
    } else if point.x > origin.x {
      closest.x = point.x
    }
    if origin.y + size.height < point.y {
      closest.y += size.height
    } else if point.y > origin.y {
      closest.y = point.y
    }

    let a = pow(Double(closest.y - point.y), 2)
    let b = pow(Double(closest.x - point.x), 2)
    return CGFloat(sqrt(a + b))
  }
}
