import HamsterKit
@testable import HamsterKeyboardKit
import XCTest

final class KeyTextLabelTest: XCTestCase {
  /// 画出来的笔画要和字形一样高，没有被切掉
  func testTailsAreNotCut() throws {
    let long = UIFont.familyNames.compactMap { UIFont(name: $0, size: 100) }.filter(KeyboardFonts.hasLongTails)
    print("尾巴长的字体：", long.map(\.fontName))
    try XCTSkipIf(long.isEmpty)
    for font in long.prefix(5) + [UIFont.systemFont(ofSize: 100)] {
      let label = KeyTextLabel(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
      let frame = CGRect(x: 0, y: 100, width: 300, height: font.lineHeight * 0.9)
      let page = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
      page.addSubview(label)
      label.frame = font.familyName == UIFont.systemFont(ofSize: 1).familyName ? page.bounds : frame
      label.textAlignment = .center
      label.font = font
      label.textColor = .black
      label.text = "g"
      label.layoutIfNeeded()
      ([label] + label.subviews).forEach { $0.layer.displayIfNeeded() }
      let format = UIGraphicsImageRendererFormat()
      format.scale = 2
      let picture = UIGraphicsImageRenderer(bounds: page.bounds, format: format).image { page.layer.render(in: $0.cgContext) }
      XCTAssertEqual(inkHeight(picture), glyphHeight(font), accuracy: 1.5, font.fontName)
    }
  }

  private func glyphHeight(_ font: UIFont) -> CGFloat {
    CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(NSAttributedString(string: "g", attributes: [.font: font])), .useGlyphPathBounds).height
  }

  private func inkHeight(_ picture: UIImage) -> CGFloat {
    let image = picture.cgImage!, width = image.width, height = image.height
    var alpha = [UInt8](repeating: 0, count: width * height)
    let context = CGContext(data: &alpha, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let rows = (0 ..< height).filter { row in alpha[row * width ..< (row + 1) * width].contains { $0 < 128 } }
    return CGFloat((rows.last ?? 0) - (rows.first ?? 0) + 1) / picture.scale
  }
}
