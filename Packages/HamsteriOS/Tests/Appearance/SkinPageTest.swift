@testable import HamsteriOS
import HamsterKeyboardKit
import HamsterKit
import XCTest

@MainActor
final class SkinPageTest: XCTestCase {
  /// 左红、中绿、右蓝，各 400 宽
  private let picture: UIImage = {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 400), format: format).image { context in
      for (index, color) in [UIColor.red, .green, .blue].enumerated() {
        color.setFill()
        context.fill(CGRect(x: index * 400, y: 0, width: 400, height: 400))
      }
    }
  }()

  private func center(_ image: UIImage) -> [Int] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let image = image.cgImage!
    context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
    return bytes.prefix(3).map { $0 > 200 ? 1 : 0 }
  }

  func testCropFollowsScrollAndZoom() throws {
    let page = CropViewController(image: picture, ratio: 1) { _ in }
    page.loadViewIfNeeded()
    page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
    page.view.layoutIfNeeded()
    // 一打开取正中间
    let middle = try XCTUnwrap(page.cropped())
    XCTAssertEqual(middle.size.width, 400, accuracy: 2)
    XCTAssertEqual(middle.size.height, 400, accuracy: 2)
    XCTAssertEqual(center(middle), [0, 1, 0])
    page.scroll.contentOffset = .zero
    XCTAssertEqual(center(try XCTUnwrap(page.cropped())), [1, 0, 0])
    // 放大一倍，取到的就小一半
    page.scroll.zoomScale *= 2
    page.scroll.contentOffset = CGPoint(x: page.scroll.contentSize.width - page.scroll.bounds.width, y: 0)
    let zoomed = try XCTUnwrap(page.cropped())
    XCTAssertEqual(zoomed.size.width, 200, accuracy: 2)
    XCTAssertEqual(center(zoomed), [0, 0, 1])
  }

  func testStarterSkinHasNoProblems() throws {
    let id = SkinStore.newName(), old = SkinStore.current
    defer {
      try? SkinStore.remove(id)
      SkinStore.current = old
    }
    try SkinStarter.save(picture, as: id)
    XCTAssertEqual(Skin.problems(try SkinStore.text(id), in: SkinStore.folder(id)), [])
    XCTAssertFalse(SkinStore.newName() == id)
  }

  func testEditorSavesAndFollowsOutsideChanges() async throws {
    let id = SkinStore.newName()
    defer { try? SkinStore.remove(id) }
    try SkinStore.save("name: 甲", as: id)
    let editor = SkinEditor(id: id)
    editor.skin.cornerRadius = 5
    try await Task.sleep(nanoseconds: 500_000_000)
    XCTAssertEqual(try SkinStore.load(id).cornerRadius, 5)
    // AI 在别处改了
    try SkinStore.save("name: 乙", as: id)
    editor.reload()
    XCTAssertEqual(editor.skin.name, "乙")
    XCTAssertNil(editor.skin.cornerRadius)
    try await Task.sleep(nanoseconds: 500_000_000)
    XCTAssertEqual(try SkinStore.text(id), "name: 乙", "没改就不该重写文件")
  }

  func testSettingsAreCheckedBeforeAnyChange() throws {
    let old = AssistantSettings.holdSpaceToTalk
    XCTAssertThrowsError(try MCPService.change(["holdSpaceToTalk": !old, "没有这项": 1]))
    XCTAssertThrowsError(try MCPService.change(["holdSpaceToTalk": !old, "apiKey": "x"]))
    XCTAssertThrowsError(try MCPService.change(["holdSpaceToTalk": !old, "translateEngine": "nobody"]))
    XCTAssertEqual(AssistantSettings.holdSpaceToTalk, old)
  }
}
