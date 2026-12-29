@testable import HamsterKit
import XCTest

final class UpdateTest: XCTestCase {
  private var root: URL!
  private var phone: URL { root.appendingPathComponent("phone") }
  private var new: URL { root.appendingPathComponent("new") }
  private var backup: URL { root.appendingPathComponent("backup") }

  override func setUp() { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  private func write(_ files: [String: String], to folder: URL) throws {
    for (path, text) in files {
      let url = folder.appendingPathComponent(path)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url)
    }
  }

  private func read(_ folder: URL) throws -> [String: String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).reduce(into: [:]) {
      if let text = try? String(contentsOf: folder.appendingPathComponent($1), encoding: .utf8) { $0[$1] = text }
    }
  }

  private let personal = [
    "rime_frost.userdb/000003.log": "记录", "rime_frost.userdb.txt": "记录", "lua/habit.txt": "习惯", "lua/en_habit.txt": "英文",
    "custom_phrase.txt": "短语", "default.custom.yaml": "设置", "rime_frost.custom.yaml": "设置", "user.yaml": "u", "installation.yaml": "i",
    "sync/a/rime_frost.userdb.txt": "同步", "cn_dicts_common/user.dict.yaml": "自造", "lua/cold_word_drop/drop_words.lua": "屏蔽",
  ]

  func testFrostKeepsPersonalData() throws {
    var before = personal
    before["rime_frost.schema.yaml"] = "旧"
    before["cn_dicts/base.dict.yaml"] = "旧词"
    before["cn_dicts/8105.dict.yaml"] = "没变"
    before["sogou.dict.yaml"] = "自己加的"
    try write(before, to: phone)
    // 新包里就算带着同名文件，也不能盖掉个人的
    var pack = personal.mapValues { _ in "官方" }
    pack["rime_frost.schema.yaml"] = "新"
    pack["cn_dicts/base.dict.yaml"] = "新词"
    pack["cn_dicts/8105.dict.yaml"] = "没变"
    pack["cn_dicts_new/x.dict.yaml"] = "新增"
    try write(pack, to: new)

    XCTAssertEqual(try FrostUpdate.apply(new, version: "2.0", to: phone, backup: backup), 3)
    let after = try read(phone)
    for (path, text) in personal { XCTAssertEqual(after[path], text, path) }
    XCTAssertEqual(after["cn_dicts/base.dict.yaml"], "新词")
    XCTAssertEqual(after["cn_dicts_new/x.dict.yaml"], "新增")
    XCTAssertEqual(after["sogou.dict.yaml"], "自己加的")
    XCTAssertEqual(FrostUpdate.installed(in: phone), "2.0")

    try FrostUpdate.restore(backup, to: phone)
    XCTAssertEqual(try read(phone), before)
    XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
  }

  func testWrongPackChangesNothing() throws {
    try write(["rime_frost.schema.yaml": "旧"], to: phone)
    try write(["readme": "x"], to: new)
    XCTAssertThrowsError(try FrostUpdate.apply(new, version: "2.0", to: phone, backup: backup))
    XCTAssertEqual(try read(phone), ["rime_frost.schema.yaml": "旧"])
  }

  func testRelease() throws {
    func reply(_ url: String) -> Data {
      Data(#"{"tag_name":"1.0.6","assets":[{"name":"other.txt","digest":null,"browser_download_url":"https://github.com/a"},{"name":"rime-frost-schemas.zip","digest":"sha256:ab12","browser_download_url":"\#(url)"}]}"#.utf8)
    }
    let release = try FrostUpdate.parse(reply("https://github.com/gaboolic/rime-frost/releases/download/1.0.6/rime-frost-schemas.zip"))
    XCTAssertEqual(release.version, "1.0.6")
    XCTAssertEqual(release.sha256, "ab12")
    XCTAssertThrowsError(try FrostUpdate.parse(reply("https://example.com/rime-frost-schemas.zip")))
  }

  func testChecksum() throws {
    try write(["a": "abc"], to: root)
    XCTAssertEqual(try FrostUpdate.checksum(root.appendingPathComponent("a")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  func testModelChoice() {
    let known: Set = ["mt-1"]
    // 有新的免费模型就换
    XCTAssertEqual(ModelUpdate.next(current: "mt-1", free: ["mt-2", "mt-1"], known: known, available: ["mt-1", "mt-2"]), "mt-2")
    // 已经是最新
    XCTAssertNil(ModelUpdate.next(current: "mt-2", free: ["mt-2", "mt-1"], known: known, available: ["mt-1", "mt-2"]))
    // 名单里有、服务商还没提供，就不换
    XCTAssertNil(ModelUpdate.next(current: "mt-1", free: ["mt-2", "mt-1"], known: known, available: ["mt-1"]))
    // 自己另选的不动，除非已经下架
    XCTAssertNil(ModelUpdate.next(current: "paid", free: ["mt-2"], known: known, available: ["paid", "mt-2"]))
    XCTAssertEqual(ModelUpdate.next(current: "paid", free: ["mt-2"], known: known, available: ["mt-2"]), "mt-2")
    // 没列出模型时不乱动
    XCTAssertNil(ModelUpdate.next(current: "mt-1", free: ["mt-2"], known: known, available: []))
  }

  func testRecommendedModels() async throws {
    let old = Dictionary(uniqueKeysWithValues: TranslateEngine.paid.map { ($0, AssistantSettings.translateModel(for: $0)) })
    let known = AssistantSettings.knownRecommendedModels
    defer {
      old.forEach { AssistantSettings.setTranslateModel($1, for: $0) }
      AssistantSettings.knownRecommendedModels = known
    }
    TranslateEngine.paid.forEach { AssistantSettings.setTranslateModel($0.defaultModel, for: $0) }
    AssistantSettings.setTranslateModel("my-pick", for: .claude)
    let list = ["openai": "gpt-9", "claude": "haiku-9", "gemini": "flash-9", "deepseek": "deep-9", "siliconflow": "paid"]
    var tried: [String] = []
    // OpenAI 能用；Claude 是自己选的；Gemini 没填 Key；DeepSeek 试用不过
    let notes = await ModelUpdate.follow(list, hasKey: { $0 != .gemini }, works: { tried.append($0.translateModel); return $0.engine == .openai })
    XCTAssertEqual(tried, ["gpt-9", "deep-9"])
    XCTAssertEqual(notes.count, 2)
    XCTAssertEqual(TranslateEngine.paid.map { AssistantSettings.translateModel(for: $0) }, ["gpt-9", "my-pick", "gemini-2.5-flash-lite", "deepseek-flash"])
    // 推荐过的都记着，下次还能接着换
    _ = await ModelUpdate.follow(["openai": "gpt-10"], hasKey: { _ in true }, works: { _ in true })
    XCTAssertEqual(AssistantSettings.translateModel(for: .openai), "gpt-10")
  }

  func testModelListKeepsOldFormat() throws {
    let old = try JSONDecoder().decode(FreeModels.self, from: Data(#"{"translate":["a"],"speech":["b"],"checked":"2026-12-29"}"#.utf8))
    XCTAssertNil(old.recommended)
    let new = try JSONDecoder().decode(FreeModels.self, from: Data(#"{"translate":["a"],"speech":["b"],"recommended":{"openai":"c"}}"#.utf8))
    XCTAssertEqual(new.recommended, ["openai": "c"])
  }
}
