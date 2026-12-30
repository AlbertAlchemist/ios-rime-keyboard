import HamsterKit
@testable import HamsterKeyboardKit
import XCTest

@MainActor
final class SkinTest: XCTestCase {
  private let id = "测试-\(UUID().uuidString.prefix(6))"
  private var oldSkin: String?, oldFont: String?

  override func setUp() async throws {
    oldSkin = SkinStore.current
    oldFont = KeyboardFonts.selected
  }

  override func tearDown() async throws {
    try? SkinStore.remove(id)
    SkinStore.current = oldSkin
    KeyboardFonts.selected = oldFont
    SkinStore.activate()
  }

  private func picture(_ color: UIColor, _ size: CGSize = CGSize(width: 300, height: 200)) -> UIImage {
    UIGraphicsImageRenderer(size: size).image { color.setFill(); $0.fill(CGRect(origin: .zero, size: size)) }
  }

  /// 图上某一点的颜色，0...255
  private func pixel(_ image: UIImage, x: CGFloat, y: CGFloat) -> [Int] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let image = image.cgImage!
    context.draw(image, in: CGRect(x: -CGFloat(image.width) * x, y: -CGFloat(image.height) * (1 - y), width: CGFloat(image.width), height: CGFloat(image.height)))
    return bytes.prefix(3).map(Int.init)
  }

  // MARK: - 读写

  func testGuideIsAWorkingSkin() throws {
    // 说明里的例子要能直接用：除了图片不存在，没有别的问题
    let lines = Skin.guide.components(separatedBy: "\n")
    let start = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("name:") }), end = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("让字看得清") })
    let yaml = lines[start ..< end].joined(separator: "\n")
    let found = Skin.problems(yaml, in: SkinStore.folder(id))
    XCTAssertEqual(found.filter { !$0.contains("图片") }, [])
    XCTAssertEqual(found.count, 8, "\(found)")
    let skin = try Skin.parse(yaml)
    XCTAssertEqual(skin.keys?["，"]?.color, "#FFE08A")
    XCTAssertEqual(skin.toolbar?.heightOfToolbar, 50)
    XCTAssertEqual(try Skin.parse(skin.yaml()), skin)
  }

  func testProblemsNameTheMistakes() {
    let found = Skin.problems("colours: {key: \"#FFFFFF\"}\ncolors: {key: red, txt: \"#000000\"}\nkeys: {a: {colour: \"#000000\", color: \"#12\"}}\nhaptics: {style: strong}\nfont: nope", in: SkinStore.folder(id)).joined(separator: "\n")
    for part in ["colours", "colors.txt", "colors.key", "keys.a.colour", "keys.a", "haptics.style", "nope"] { XCTAssertTrue(found.contains(part), "\(part) 没报出来：\(found)") }
    XCTAssertEqual(Skin.problems("cornerRadius: 很圆", in: SkinStore.folder(id)).count, 1)
    XCTAssertEqual(Skin.problems("", in: SkinStore.folder(id)), [])
  }

  func testStoreRefusesBadNamesAndText() {
    for name in ["", ".x", "a/b", "../a"] { XCTAssertThrowsError(try SkinStore.save("name: a", as: name)) }
    XCTAssertThrowsError(try SkinStore.save("cornerRadius: [1", as: id))
    XCTAssertFalse(SkinStore.list().contains(id))
    XCTAssertThrowsError(try SkinStore.use(id))
  }

  func testHexRoundTrip() {
    for hex in ["#FF6B5E", "#00000080", "#FFFFFF"] { XCTAssertEqual(Skin.hex(Skin.color(hex)!), hex) }
    XCTAssertNil(Skin.color("red"))
  }

  // MARK: - 套用

  func testDarkColorsFallBackToLight() throws {
    let skin = try Skin.parse("colors: {key: \"#FF0000\", text: \"#00FF00\"}\ndark: {key: \"#0000FF\"}")
    XCTAssertEqual(Skin.hex(skin.color(\.key, dark: true)!), "#0000FF")
    XCTAssertEqual(Skin.hex(skin.color(\.text, dark: true)!), "#00FF00")
    XCTAssertEqual(Skin.hex(skin.color(\.key, dark: false)!), "#FF0000")
  }

  func testSingleKeyBeatsEverything() throws {
    let skin = try Skin.parse("colors: {functionKey: \"#111111\"}\nkeys: {a: {color: \"#FF0000\", textColor: \"#00FF00\"}, 换行: {color: \"#0000FF\"}}")
    func color(_ action: KeyboardAction, _ label: String? = nil) -> String {
      var style = KeyboardButtonStyle(backgroundColor: .white, foregroundColor: .black)
      skin.dress(&style, action: action, label: label, isPressed: false, dark: false)
      return Skin.hex(style.backgroundColor!)
    }
    XCTAssertEqual(color(.character("A")), "#FF0000")
    XCTAssertEqual(color(.character("b")), "#FFFFFF")
    XCTAssertEqual(color(.backspace), "#111111")
    XCTAssertEqual(color(.primary(.return), "换行"), "#0000FF")
  }

  func testSkinChangesLayoutAndSavedStyleWins() throws {
    let base = HamsterConfiguration(toolbar: KeyboardToolbarConfiguration(heightOfToolbar: 40, candidateWordFontSize: 10))
    let skin = try Skin.parse("toolbar: {heightOfToolbar: 60, candidateWordFontSize: 20}\nstyle: {plateRadius: 3, toolbarIconSize: 9}")
    let result = LiveStyle.apply("toolbar: {candidateWordFontSize: 30}\nstyle: {plateRadius: 4}", to: base, skin: skin)
    XCTAssertEqual(result?.toolbar?.heightOfToolbar, 60)
    XCTAssertEqual(result?.toolbar?.candidateWordFontSize, 30)
    XCTAssertEqual(KeyboardStyle.current.plateRadius, 4)
    XCTAssertEqual(KeyboardStyle.current.toolbarIconSize, 9)
    _ = LiveStyle.apply(nil, to: base)
    XCTAssertNil(KeyboardStyle.current.plateRadius)
  }

  func testUsingASkinWithFontReplacesOwnChoice() throws {
    KeyboardFonts.selected = KeyboardFonts.rounded
    try SkinStore.save("font: journal", as: id)
    try SkinStore.use(id)
    SkinStore.activate()
    XCTAssertEqual(KeyboardFonts.active, KeyboardFonts.journal)
    try SkinStore.remove(id)
    SkinStore.activate()
    XCTAssertEqual(KeyboardFonts.active, KeyboardFonts.system)
  }

  func testImagesShrinkAndCannotEscape() throws {
    let file = try SkinStore.add(picture(.red, CGSize(width: 3000, height: 1000)), to: id, name: "background", maxPixels: 900)
    let image = try XCTUnwrap(Skin.image(file, in: SkinStore.folder(id), maxPixels: 2000)?.cgImage)
    XCTAssertEqual([image.width, image.height], [900, 300])
    XCTAssertNil(Skin.image("../\(id)/\(file)", in: SkinStore.folder(id), maxPixels: 100))
  }

  // MARK: - 真的画出来

  func testKeyboardIsDrawnWithSkin() throws {
    KeyboardFonts.selected = nil
    SkinStore.current = nil
    let plain = try XCTUnwrap(KeyboardSnapshot.image(dark: false))
    XCTAssertGreaterThan(plain.size.height, 200)
    // 第一排字母下面、两排之间的缝，露出来的是背景
    let background = try SkinStore.add(picture(.red), to: id, name: "background", maxPixels: 300)
    let key = try SkinStore.add(picture(.blue), to: id, name: "key", maxPixels: 100)
    try SkinStore.save("background: {image: \(background)}\nkeyImages: {key: \(key)}\ncolors: {plate: \"#00FF00\"}", as: id)
    try SkinStore.use(id)
    let skinned = try XCTUnwrap(KeyboardSnapshot.image(dark: false))
    let attachment = XCTAttachment(image: skinned)
    attachment.lifetime = .keepAlways
    add(attachment)
    XCTAssertEqual(skinned.size, plain.size)
    var red = 0, blue = 0, green = 0
    for x in stride(from: 0.01, to: 1, by: 0.02) {
      for y in stride(from: 0.01, to: 1, by: 0.02) {
        let color = pixel(skinned, x: x, y: y)
        if color[0] > 200, color[1] < 60, color[2] < 60 { red += 1 }
        if color[2] > 200, color[0] < 60, color[1] < 60 { blue += 1 }
        if color[1] > 200, color[0] < 60, color[2] < 60 { green += 1 }
      }
    }
    XCTAssertGreaterThan(red, 100)
    XCTAssertGreaterThan(blue, 800)
    XCTAssertGreaterThan(green, 50)
  }

  func testForcedAppearanceBeatsTheSystem() {
    let old = AppearanceMode.current
    defer { AppearanceMode.current = old }
    SkinStore.current = nil
    SkinStore.activate()
    let light = UITraitCollection(userInterfaceStyle: .light), dark = UITraitCollection(userInterfaceStyle: .dark)
    XCTAssertEqual(AppearanceMode.automatic.applied(to: dark).userInterfaceStyle, .dark)
    XCTAssertEqual(AppearanceMode.light.applied(to: dark).userInterfaceStyle, .light)
    XCTAssertEqual(AppearanceMode.dark.applied(to: light).userInterfaceStyle, .dark)

    let context = KeyboardContext(), appearance = StandardKeyboardAppearance(keyboardContext: context)
    AppearanceMode.current = .automatic
    context.traitCollection = light
    XCTAssertLessThan(appearance.backgroundStyle.backgroundColor?.cgColor.alpha ?? 0, 0.1, "跟着系统时露出系统的底")
    AppearanceMode.current = .dark
    context.traitCollection = AppearanceMode.current.applied(to: light)
    XCTAssertTrue(context.hasDarkColorScheme)
    XCTAssertEqual(appearance.backgroundStyle.backgroundColor, .keyboardBackdrop(dark: true))
    // 预览要哪种就画哪种，不受这项影响
    XCTAssertNotEqual(KeyboardSnapshot.image(dark: false)?.pngData(), KeyboardSnapshot.image(dark: true)?.pngData())
  }

  func testFontChangesOnlyKeys() throws {
    SkinStore.current = nil
    let context = KeyboardContext()
    let appearance = StandardKeyboardAppearance(keyboardContext: context)
    func fonts() -> (key: UIFont, candidate: UIFont) {
      SkinStore.activate()
      return (appearance.buttonStyle(for: .character("a"), isPressed: false).font!, appearance.candidateBarStyle.candidateTextFont)
    }
    KeyboardFonts.selected = KeyboardFonts.system
    let plain = fonts()
    KeyboardFonts.selected = KeyboardFonts.serif
    let serif = fonts()
    XCTAssertNotEqual(serif.key.fontName, plain.key.fontName)
    XCTAssertEqual(serif.key.pointSize, plain.key.pointSize)
    XCTAssertEqual(serif.candidate, plain.candidate)
    XCTAssertEqual(UIFont.systemFont(ofSize: 20).familyName, plain.key.familyName)
    KeyboardFonts.selected = "family:没有这个字体"
    XCTAssertEqual(fonts().key.fontName, plain.key.fontName)
  }
}
