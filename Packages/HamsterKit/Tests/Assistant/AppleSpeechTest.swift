@testable import HamsterKit
import XCTest

final class AppleSpeechTest: XCTestCase {
  func testTidy() {
    XCTAssertEqual(AppleSpeech.tidy("今天怎么样 ？我们下午 3:00去公园 ，带上你的 iPad和充电宝。"), "今天怎么样？我们下午3:00去公园，带上你的iPad和充电宝。")
    XCTAssertEqual(AppleSpeech.tidy(" Can we move it to Friday? "), "Can we move it to Friday?")
    XCTAssertEqual(AppleSpeech.tidy("用 Visual Studio 写"), "用Visual Studio写")
    XCTAssertEqual(AppleSpeech.tidy(" you"), "")
  }
}
