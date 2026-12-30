//
//  KeyTextLabel.swift
//
//  按键上的字。手写字体的尾巴常比字体自己写的行高长，会伸出文字框被切平，这种字体另用一层更高的画布自己画。
//

import HamsterKit
import UIKit

final class KeyTextLabel: UILabel {
  private var drawing: Drawing?

  override var text: String? { didSet { update() } }
  override var font: UIFont! { didSet { update() } }
  override var textColor: UIColor! { didSet { update() } }

  /// 上下各多半个框
  private var canvas: CGRect { bounds.insetBy(dx: 0, dy: -bounds.height / 2) }

  private func update() {
    let isLong = KeyboardFonts.hasLongTails(font)
    if isLong, drawing == nil {
      let view = Drawing(frame: canvas)
      view.label = self
      view.isOpaque = false
      view.isUserInteractionEnabled = false
      view.contentMode = .redraw
      addSubview(view)
      drawing = view
    }
    drawing?.isHidden = !isLong
    drawing?.setNeedsDisplay()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    drawing?.frame = canvas
    drawing?.setNeedsDisplay()
  }

  override func drawText(in rect: CGRect) {
    if drawing?.isHidden != false { super.drawText(in: rect) }
  }

  private final class Drawing: UIView {
    weak var label: UILabel?

    override func draw(_ rect: CGRect) {
      guard let context = UIGraphicsGetCurrentContext(), let label = label, let text = label.text, !text.isEmpty, var font = label.font else { return }
      let color = label.textColor ?? .label
      func line() -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color.resolvedColor(with: traitCollection)])) }
      var found = line(), width = CTLineGetTypographicBounds(found, nil, nil, nil)
      if label.adjustsFontSizeToFitWidth, width > bounds.width {
        font = font.withSize(font.pointSize * max(label.minimumScaleFactor, bounds.width / width))
        found = line()
        width = CTLineGetTypographicBounds(found, nil, nil, nil)
      }
      // 小写字母按字身居中，尾巴在下面有地方；其他的和 UILabel 一样
      let isLetter = text.count == 1 && text.first?.isLowercase == true
      let baseline = bounds.midY + (isLetter ? font.xHeight / 2 : (font.ascender + font.descender) / 2)
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(x: bounds.midX - width / 2, y: baseline)
      CTLineDraw(found, context)
    }
  }
}
