@testable import HamsterKeyboardKit
import HamsterKit
import QuartzCore
import RimeKit
import XCTest
import ZIPFoundation

/// 用真的引擎和词库试开关。要连模型一起试：
/// TEST_RUNNER_WANXIANG_GRAM=模型的路径 xcodebuild test …
final class WanxiangSwitchTest: XCTestCase {
  func testSwitch() throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "先运行 make schema")
    let files = FileManager.default
    let work = files.temporaryDirectory.appendingPathComponent("Wanxiang-\(UUID().uuidString)")
    let shared = work.appendingPathComponent("Shared"), user = work.appendingPathComponent("User")
    for (zip, folder) in zip(zips, [shared, user]) {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try files.unzipItem(at: zip, to: folder, pathEncoding: .utf8)
    }
    defer {
      Rime.shared.shutdown()
      try? files.removeItem(at: work)
    }
    let id = try XCTUnwrap(["rime_frost", "wanxiang"].first { files.fileExists(atPath: user.appendingPathComponent("\($0).schema.yaml").path) })
    let custom = user.appendingPathComponent("\(id).custom.yaml")
    // 自己写过 grammar 一整段的人也要能换上
    let mine = "patch:\n  grammar:\n    language: mine\n    collocation_penalty: -9\n  translator/max_homophones: 1\n"
    try Data(mine.utf8).write(to: custom)

    func deploy() throws -> String {
      Rime.shared.shutdown()
      Rime.shared.start(Rime.createTraits(sharedSupportDir: shared.path, userDataDir: user.path), maintenance: true, fullCheck: true)
      return try String(contentsOf: user.appendingPathComponent("build/\(id).schema.yaml"), encoding: .utf8)
    }
    func value(_ key: String, _ text: String) -> [String] {
      text.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix(key + ":") }
        .map { $0.components(separatedBy: ": ")[1].replacingOccurrences(of: "\"", with: "") }
    }
    let sentences = ["qiantiandehuiyiquxiaole": "前天的会议取消了", "zhoumoxiangqujingduwan": "周末想去京都玩", "fuwuqiyoulianbushangle": "服务器又连不上了"]
    /// 对了几句，最慢的一个键用了几毫秒
    func right() throws -> (count: Int, slowest: Int) {
      var slowest = 0.0
      Rime.shared.createSession()
      XCTAssertTrue(Rime.shared.setSchema(id))
      Rime.shared.asciiMode(false)
      let count = sentences.filter { keys, text in
        for key in keys {
          let start = CACurrentMediaTime()
          _ = Rime.shared.inputKey(String(key))
          slowest = max(slowest, CACurrentMediaTime() - start)
        }
        defer { Rime.shared.cleanComposition() }
        return Rime.shared.candidateList().first?.text == text
      }.count
      return (count, Int(slowest * 1000))
    }

    let before = try deploy()
    XCTAssertTrue(value("language", before).contains("mine"))
    let first = try right(), plain = try right(), plainMemory = footprint()

    if let path = ProcessInfo.processInfo.environment["WANXIANG_GRAM"] {
      let copy = work.appendingPathComponent("download")
      try files.copyItem(at: URL(fileURLWithPath: path), to: copy)
      try WanxiangModel.install(copy, checksum: nil, in: user)
    }
    XCTAssertEqual(try WanxiangModel.turnOn([id], in: user), [id])
    let on = try deploy()
    XCTAssertTrue(value("language", on).contains(WanxiangModel.name))
    XCTAssertFalse(value("language", on).contains("mine"))
    XCTAssertTrue(value("collocation_penalty", on).contains("-14"))
    XCTAssertTrue(value("max_homophones", on).contains("4"))
    if WanxiangModel.isDownloaded(in: user) {
      let cold = try right(), warm = try right()
      print("[Wanxiang] 换之前对 \(plain.count) 句，最慢的键 \(first.slowest)、\(plain.slowest) 毫秒，\(plainMemory) MB；换之后对 \(warm.count) 句，最慢的键 \(cold.slowest)、\(warm.slowest) 毫秒，\(footprint()) MB")
      XCTAssertEqual(warm.count, sentences.count)
    }

    try WanxiangModel.turnOff(in: user)
    XCTAssertEqual(try String(contentsOf: custom, encoding: .utf8), mine)
    let after = try deploy()
    for key in ["language", "collocation_penalty", "max_homophones"] { XCTAssertEqual(value(key, after), value(key, before)) }
  }

  /// iOS 按这个数限制键盘的内存
  private func footprint() -> UInt64 {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return info.phys_footprint >> 20
  }
}
