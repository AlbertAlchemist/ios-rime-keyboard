@testable import HamsterKeyboardKit
import HamsterKit
import UIKit
import XCTest

/// 打得快时不能丢字母
@MainActor
final class FastTypingTest: XCTestCase {
  private final class Finger: UITouch {
    var point = CGPoint.zero, time = 0.0, state = UITouch.Phase.began
    weak var board: UIView?
    override var timestamp: TimeInterval { time }
    override var phase: UITouch.Phase { state }
    override var tapCount: Int { 1 }
    override func location(in view: UIView?) -> CGPoint { board!.convert(point, to: view) }
  }

  private final class Recorder: KeyboardActionHandler {
    var text = ""
    func canHandle(_ gesture: KeyboardGesture, on action: KeyboardAction) -> Bool { true }
    func handle(_ action: KeyboardAction) {}
    func handle(_ gesture: KeyboardGesture, on key: Key) {}
    func handleDrag(on action: KeyboardAction, from startLocation: CGPoint, to currentLocation: CGPoint) {}
    func handle(_ gesture: KeyboardGesture, on action: KeyboardAction) {
      if case .release = gesture, case .character(let letter) = action { text += letter }
    }
  }

  private let recorder = Recorder()
  private let handwriting = Handwriting()
  private var typed = "", ink: [[InkPoint]] = []
  private let board = KeyboardTouchView(frame: CGRect(x: 0, y: 0, width: 160, height: 54))

  /// 四个键 n i h a，各宽 40，左右留 3 的空隙
  override func setUp() async throws {
    let context = KeyboardContext()
    for (index, letter) in ["n", "i", "h", "a"].enumerated() {
      let button = KeyboardButton(
        row: 0, column: index,
        item: KeyboardLayoutItem(action: .character(letter), size: .init(width: .input, height: 54), insets: .zero),
        actionHandler: recorder, keyboardContext: context, rimeContext: RimeContext(),
        calloutContext: .disabled, appearance: StandardKeyboardAppearance(keyboardContext: context))
      button.frame = CGRect(x: Double(index) * 40 + 3, y: 3, width: 34, height: 48)
      board.addSubview(button)
    }
    // 手写一直开着，打字不能受影响
    handwriting.isEnabled = { true }
    handwriting.composition = { [weak self] in self?.typed ?? "" }
    handwriting.clearComposition = { [weak self] in self?.typed = "" }
    handwriting.pause = 0.05
    handwriting.read = { [weak self] strokes in
      await MainActor.run { self?.ink = strokes }
      return .init(best: "十", others: "十 干")
    }
    board.handwriting = handwriting
  }

  private func down(_ x: Double, y: Double = 27, at time: Double) -> Finger {
    let finger = Finger()
    finger.board = board
    finger.point = CGPoint(x: x, y: y)
    finger.time = time
    board.touchesBegan([finger], with: nil)
    return finger
  }

  private func move(_ finger: Finger, dx: Double = 0, dy: Double = 0, at time: Double) {
    finger.point.x += dx
    finger.point.y += dy
    finger.time = time
    finger.state = .moved
    board.touchesMoved([finger], with: nil)
  }

  private func up(_ finger: Finger, at time: Double) {
    finger.time = time
    finger.state = .ended
    board.touchesEnded([finger], with: nil)
  }

  func testOverlappingKeys() {
    let n = down(20, at: 0), i = down(60, at: 0.05)
    up(n, at: 0.08)
    let h = down(100, at: 0.1)
    up(i, at: 0.12)
    up(h, at: 0.15)
    XCTAssertEqual(recorder.text, "nih")
  }

  func testSameKeyTwiceBeforeLifting() {
    let first = down(20, at: 0), second = down(22, at: 0.06)
    up(first, at: 0.09)
    up(second, at: 0.12)
    XCTAssertEqual(recorder.text, "nn")
  }

  func testOneFingerSeenAsTwo() {
    let first = down(20, at: 0), second = down(24, at: 0.005)
    up(first, at: 0.06)
    up(second, at: 0.06)
    XCTAssertEqual(recorder.text, "n")
  }

  func testFingerSlides() {
    for (dx, dy) in [(24.0, 2.0), (-2, 26), (18, 18), (3, -40)] {
      recorder.text = ""
      let finger = down(60, at: 0)
      move(finger, dx: dx, dy: dy, at: 0.04)
      up(finger, at: 0.08)
      XCTAssertEqual(recorder.text, "i", "滑动 \(dx), \(dy)")
    }
  }

  func testTapInGap() {
    let finger = down(41, y: 1, at: 0)
    up(finger, at: 0.05)
    XCTAssertEqual(recorder.text, "i")
  }

  func testTwoFingersInOneEvent() {
    let fingers = [(100.0, 0.02), (20, 0)].map { x, time in
      let finger = Finger()
      finger.board = board
      finger.point = CGPoint(x: x, y: 27)
      finger.time = time
      return finger
    }
    board.touchesBegan(Set(fingers), with: nil)
    fingers.forEach { up($0, at: 0.08) }
    XCTAssertEqual(recorder.text, "nh")
  }

  // MARK: 直接手写

  /// 分 8 步划过去
  private func draw(_ finger: Finger, dx: Double, dy: Double, from start: Double, lasting time: Double) {
    for step in 1 ... 8 { move(finger, dx: dx / 8, dy: dy / 8, at: start + time * Double(step) / 8) }
  }

  func testWriting() async throws {
    let proxy = PreviewTextDocumentProxy()
    handwriting.proxy = { proxy }
    let first = down(20, at: 1)
    draw(first, dx: 90, dy: 4, from: 1, lasting: 0.2)
    up(first, at: 1.2)
    XCTAssertTrue(handwriting.isWriting)
    let second = down(60, y: 5, at: 1.4)
    draw(second, dx: 0, dy: 44, from: 1.4, lasting: 0.15)
    up(second, at: 1.55)
    // 写字途中的一点也是笔画，不是打字
    up(down(100, at: 1.7), at: 1.75)
    XCTAssertEqual(recorder.text, "")
    try await Task.sleep(nanoseconds: 400_000_000)
    XCTAssertEqual(ink.count, 3)
    XCTAssertFalse(handwriting.isWriting)
    XCTAssertEqual(handwriting.bar?.candidates, ["十", "干"])
    // 写完接着打字
    up(down(60, at: 3), at: 3.05)
    XCTAssertEqual(recorder.text, "i")
    XCTAssertNil(handwriting.bar)
  }

  func testDotFirst() {
    let dot = down(60, y: 10, at: 1)
    move(dot, dx: 8, dy: 8, at: 1.05)
    up(dot, at: 1.08)
    XCTAssertEqual(recorder.text, "i")
    typed = "i"
    let next = down(20, at: 1.3)
    draw(next, dx: 80, dy: 0, from: 1.3, lasting: 0.2)
    XCTAssertTrue(handwriting.isWriting)
    XCTAssertEqual(typed, "", "起笔那一点打出的字母要收回")
  }

  func testNotWritingWhileTyping() {
    typed = "ni"
    let finger = down(20, at: 1)
    draw(finger, dx: 80, dy: 0, from: 1, lasting: 0.2)
    up(finger, at: 1.2)
    XCTAssertFalse(handwriting.isWriting)
    XCTAssertEqual(recorder.text, "n")
  }

  func testRule() {
    func line(_ dx: Double, _ dy: Double, _ time: Double) -> [InkPoint] {
      (0 ... 8).map { InkPoint(location: CGPoint(x: dx * Double($0) / 8, y: dy * Double($0) / 8), time: time * Double($0) / 8) }
    }
    XCTAssertFalse(InkRule.isWriting(line(30, 5, 0.12), isSwipe: false, isUp: false))
    XCTAssertFalse(InkRule.isWriting(line(60, 5, 0.05), isSwipe: false, isUp: false))
    XCTAssertTrue(InkRule.isWriting(line(60, 5, 0.15), isSwipe: false, isUp: false))
    // 上划打数字，多长都不是写字
    XCTAssertFalse(InkRule.isWriting(line(3, -120, 0.3), isSwipe: true, isUp: true))
    XCTAssertTrue(InkRule.isWriting(line(3, 120, 0.3), isSwipe: true, isUp: false))
  }
}
