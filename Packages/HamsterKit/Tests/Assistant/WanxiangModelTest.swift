@testable import HamsterKit
import XCTest

final class WanxiangModelTest: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  override func tearDown() { try? FileManager.default.removeItem(at: folder) }

  private func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
  private func read(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
  private let pinyin = "schema:\n  schema_id: a\nengine:\n  translators:\n    - script_translator\ntranslator:\n  dictionary: a\n"

  /// 关掉后要和原来一个字都不差
  func testComesBackExactly() {
    for text in [
      "", "patch:\n", "patch:", "# 说明\npatch:\n  \"switches/@0/reset\": 0\n",
      "patch:\r\n  grammar:\r\n    language: fcitx-zh-hans\r\n  translator/contextual_suggestions: true\r\n",
      "patch:   # 我的\n\n    # 注释\n    'translator/max_homophones': 1\n    \"grammar/language\": other\n    a: [ 1, 2 ]\n",
      "config_version: 1\n",
    ] {
      let on = WanxiangModel.adding(to: text)
      XCTAssertEqual(WanxiangModel.removing(from: on), text)
      XCTAssertEqual(WanxiangModel.adding(to: on), on, "开两次要和开一次一样")
      XCTAssertEqual(on.components(separatedBy: "wanxiang-lts-zh-hans").count, 2)
    }
  }

  func testStopsOldSettings() {
    let on = WanxiangModel.adding(to: "patch:\n    'translator/max_homophones': 1\n    \"grammar/language\": other\n    b: 2\n")
    let active = on.components(separatedBy: "\n").filter { !$0.hasPrefix("#") }
    XCTAssertEqual(active.filter { $0.contains("max_homophones") }, ["    \"translator/max_homophones\": 4  # 万象开关"])
    XCTAssertFalse(active.contains { $0.contains("other") })
    XCTAssertTrue(active.contains("    b: 2"))
  }

  func testSwitch() throws {
    try write("a.schema.yaml", pinyin)
    try write("b.schema.yaml", pinyin)
    try write("b.custom.yaml", "patch:\n  x: 1\n")
    try write("wubi.schema.yaml", "engine:\n  translators:\n    - table_translator\ntranslator:\n  dictionary: w\n")
    let model = folder.appendingPathComponent("download")
    try write("download", "Rime::Grammar/1.0 模型")
    try WanxiangModel.install(model, checksum: FrostUpdate.checksum(model), in: folder)
    XCTAssertFalse(WanxiangModel.isOn(["a", "b"], in: folder))

    XCTAssertEqual(try WanxiangModel.turnOn(["a", "b", "wubi"], in: folder), ["a", "b"])
    XCTAssertTrue(WanxiangModel.isOn(["b"], in: folder))
    XCTAssertNil(read("wubi.custom.yaml"))
    try WanxiangModel.turnOff(in: folder)
    XCTAssertFalse(WanxiangModel.isOn(["a", "b"], in: folder))
    XCTAssertNil(read("a.custom.yaml"), "原来没有的文件不留下")
    XCTAssertEqual(read("b.custom.yaml"), "patch:\n  x: 1\n")
    XCTAssertTrue(WanxiangModel.isDownloaded(in: folder), "关掉后模型还在，再开不用重新下载")
    XCTAssertThrowsError(try WanxiangModel.turnOn(["wubi"], in: folder))
  }

  /// 引擎按整秒的修改时间判断要不要重新部署，连着开关每次都要看得出变了
  func testQuickSwitchIsNoticed() throws {
    try write("b.schema.yaml", pinyin)
    try write("b.custom.yaml", "patch:\n  x: 1\n")
    func time() throws -> Int {
      let date = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("b.custom.yaml").path)[.modificationDate] as? Date
      return Int(try XCTUnwrap(date).timeIntervalSince1970)
    }
    var times = [try time()]
    for _ in 0 ..< 3 {
      try WanxiangModel.turnOn(["b"], in: folder)
      times.append(try time())
      try WanxiangModel.turnOff(in: folder)
      times.append(try time())
    }
    XCTAssertEqual(times, Array(Set(times)).sorted())
  }

  func testBadDownload() throws {
    let model = folder.appendingPathComponent("download")
    try write("download", "<html>没找到</html>")
    XCTAssertThrowsError(try WanxiangModel.install(model, checksum: nil, in: folder))
    try write("download", "Rime::Grammar/1.0 少了一半")
    XCTAssertThrowsError(try WanxiangModel.install(model, checksum: "ab12", in: folder))
    XCTAssertFalse(WanxiangModel.isDownloaded(in: folder))
    XCTAssertEqual(WanxiangModel.parse(Data(#"{"assets":[{"name":"x","digest":null},{"name":"wanxiang-lts-zh-hans.gram","digest":"sha256:ab12"}]}"#.utf8)), "ab12")
  }
}
