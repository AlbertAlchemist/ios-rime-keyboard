@testable import HamsterKeyboardKit
import XCTest

final class HandwritingTest: XCTestCase {
  func testCandidates() {
    let reading = SystemHandwriting.Reading(best: "你 ", others: "你\n伱 尔\n\n尔")
    XCTAssertEqual(SystemHandwriting.candidates(reading), ["你", "伱", "尔"])
    XCTAssertEqual(SystemHandwriting.candidates(.init(best: nil, others: nil)), [])
  }

  func testDrawing() {
    let strokes = [[InkPoint(location: .zero, time: 5), InkPoint(location: CGPoint(x: 9, y: 9), time: 5.1)], [], [InkPoint(location: .zero, time: 6)]]
    let drawing = SystemHandwriting.drawing(strokes)
    XCTAssertEqual(drawing.strokes.count, 2)
    XCTAssertEqual(drawing.strokes[1].path.creationDate.timeIntervalSince(drawing.strokes[0].path.creationDate), 1, accuracy: 0.01)
  }
}
