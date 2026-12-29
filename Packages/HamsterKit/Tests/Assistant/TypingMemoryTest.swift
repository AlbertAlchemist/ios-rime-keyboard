@testable import HamsterKit
import XCTest

final class TypingMemoryTest: XCTestCase {
  private var root: URL!
  private var shared: URL { root.appendingPathComponent("Group/Rime") }
  private var home: URL { root.appendingPathComponent("Keyboard") }
  private var memory: TypingMemory { TypingMemory(home: home, shared: shared) }
  private let fm = FileManager.default

  override func setUpWithError() throws {
    root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try write("build/a.bin", "词典")
    try write("lua/habit.txt", "旧")
    try write("installation.yaml", "distribution: x\ninstallation_id: \"phone\"\n")
    try setShared("甲")
    TypingMemory.settled = 0
  }
  override func tearDown() {
    TypingMemory.settled = 60
    try? fm.removeItem(at: root)
  }

  private func write(_ name: String, _ text: String, in folder: URL? = nil) throws {
    let url = (folder ?? shared).appendingPathComponent(name)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }
  private func read(_ name: String, in folder: URL? = nil) -> String? {
    try? String(contentsOf: (folder ?? shared).appendingPathComponent(name), encoding: .utf8)
  }
  /// App 整个换掉共用目录里的词库
  private func setShared(_ words: String) throws { try? fm.removeItem(at: shared.appendingPathComponent("a.userdb")); try setData(words, in: shared) }
  private func setData(_ words: String, in folder: URL) throws {
    try write("a.userdb/CURRENT", "MANIFEST-1\n", in: folder)
    try write("a.userdb/MANIFEST-1", "m", in: folder)
    try write("a.userdb/LOCK", "", in: folder)
    try write("a.userdb/1.log", words, in: folder)
  }
  private func words(_ folder: URL) -> String? { read("a.userdb/1.log", in: folder) }
  private func open() throws -> URL {
    let session = try memory.open()
    memory.finish(session)
    return session.folder
  }
  private var copies: Int { ((try? fm.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0.hasPrefix("data-") }.count }

  /// 第一次从共用目录搬过来，方案还是用共用的
  func testMovesIn() throws {
    let folder = try open()
    XCTAssertEqual(words(folder), "甲")
    XCTAssertEqual(read("build/a.bin", in: folder), "词典")
    XCTAssertTrue(folder.appendingPathComponent("a.userdb").resolvingSymlinksInPath().path.hasPrefix(home.resolvingSymlinksInPath().path))
    // 引擎写的其他文件还是落在共用目录
    try write("lua/habit.txt", "新", in: folder)
    XCTAssertEqual(read("lua/habit.txt"), "新")
    try "x: 1".write(toFile: folder.appendingPathComponent("user.yaml").path, atomically: false, encoding: .utf8)
    XCTAssertEqual(read("user.yaml"), "x: 1")
    XCTAssertEqual(try open(), folder, "再打开还是这一份")
  }

  /// App 部署时拿旧的盖掉共用目录，键盘的不受影响，关掉后再存回去
  func testDeployKeepsMemory() throws {
    let folder = try open()
    try setData("甲乙", in: folder)
    try setShared("甲")
    try write("new.yaml", "新方案")
    try write("b.userdb/1.log", "别的词库")
    try fm.removeItem(at: shared.appendingPathComponent("build"))
    let again = try open()
    XCTAssertEqual(again, folder)
    XCTAssertEqual(words(again), "甲乙")
    XCTAssertEqual(read("new.yaml", in: again), "新方案")
    XCTAssertEqual(read("b.userdb/1.log", in: again), "别的词库")
    XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: again.appendingPathComponent("build").path), "没有了的不留空链接")
    XCTAssertTrue(try memory.export(again))
    XCTAssertEqual(words(shared), "甲乙")
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: shared.deletingLastPathComponent().path).sorted(), ["Rime"], "不留临时文件")
  }

  func testReset() throws {
    let folder = try open()
    try setData("甲乙", in: folder)
    try fm.removeItem(at: shared.appendingPathComponent("a.userdb"))
    try TypingMemory.announce(.replace, shared: shared)
    XCTAssertFalse(try memory.export(folder), "不能把重置前的盖回去")
    XCTAssertNil(words(shared))
    let new = try open()
    XCTAssertNil(words(new))
    XCTAssertFalse(memory.isCurrent(folder))
    XCTAssertEqual(words(folder), "甲乙", "换掉的先留一份")
    XCTAssertEqual(try open(), new, "同一个通知只管一次")
    XCTAssertTrue(try memory.export(new))
    try TypingMemory.announce(.replace, shared: shared)
    _ = try open()
    XCTAssertEqual(copies, 2, "只留当前的和上一份")
  }

  func testSync() throws {
    let folder = try open()
    try setData("甲乙", in: folder)
    try write("sync/phone/a.userdb.txt", "丙")
    try write("sync/pc/a.userdb.txt", "别的设备")
    try TypingMemory.announce(.merge, shared: shared)
    let session = try memory.open()
    XCTAssertEqual(session.folder, folder)
    XCTAssertEqual(session.snapshots.map { $0.path.replacingOccurrences(of: shared.path, with: "") }, ["/sync/phone/a.userdb.txt"])
    XCTAssertEqual(try memory.open().snapshots.count, 1, "没合并完就被结束，下次再来")
    memory.finish(session)
    XCTAssertEqual(try memory.open().snapshots, [])
    for _ in 0 ..< 60 { try TypingMemory.announce(.merge, shared: shared) }
    XCTAssertEqual(try memory.open().snapshots.count, 1)
    XCTAssertLessThan(try XCTUnwrap(try? String(contentsOf: shared.deletingLastPathComponent().appendingPathComponent("typing-notices.txt"), encoding: .utf8)).split(separator: "\n").count, 40)
  }

  /// 旧键盘进程开着词库被挂起了，新的不能碰它那份
  func testAnotherKeyboardHoldsIt() throws {
    let folder = try open()
    try write("a.userdb/LOCK", "", in: folder)
    let ready = root.appendingPathComponent("ready").path
    // macOS 的 struct flock：起点、长度、进程号、类型、基准
    let script = #"open(my $f, "+<", $ARGV[0]) or die; my $l = pack("qqlss", 0, 0, 0, 3, 0); fcntl($f, 8, $l) or die; open(my $r, ">", $ARGV[1]); close($r); sleep 60"#
    let holder = try spawn(["/usr/bin/perl", "-e", script, folder.appendingPathComponent("a.userdb/LOCK").path, ready])
    defer { kill(holder, SIGKILL); waitpid(holder, nil, 0) }
    for _ in 0 ..< 100 where !fm.fileExists(atPath: ready) { usleep(50000) }
    try XCTSkipUnless(fm.fileExists(atPath: ready), "没能开出另一个进程")

    let new = try open()
    XCTAssertNotEqual(new, folder)
    XCTAssertEqual(words(new), "甲")
    XCTAssertEqual(words(folder), "甲", "别人开着的不能删")
    XCTAssertTrue(memory.isCurrent(new))
    XCTAssertFalse(memory.isCurrent(folder), "旧进程醒来要知道换过了")
    try setData("甲乙", in: new)
    XCTAssertFalse(try memory.export(folder), "旧的不能盖掉新的")
    XCTAssertTrue(try memory.export(new))
    XCTAssertEqual(words(shared), "甲乙")

    kill(holder, SIGKILL)
    waitpid(holder, nil, 0)
    XCTAssertEqual(try open(), new)
    XCTAssertEqual(copies, 1, "没人用了就删掉")
  }

  /// 复制到一半被结束
  func testInterrupted() throws {
    let folder = try open()
    try setData("甲乙", in: folder)
    try write("a.userdb/CURRENT", "x", in: home.appendingPathComponent("data-half"))
    try write("CURRENT", "x", in: shared.deletingLastPathComponent().appendingPathComponent("typing-copy-half"))
    XCTAssertEqual(try open(), folder)
    XCTAssertTrue(try memory.export(folder))
    XCTAssertEqual(copies, 1)
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: shared.deletingLastPathComponent().path), ["Rime"])
    // 索引和数据对不上的不能拿去盖掉好的
    try write("a.userdb/CURRENT", "MANIFEST-9\n", in: folder)
    XCTAssertThrowsError(try memory.export(folder))
    XCTAssertEqual(words(shared), "甲乙")
    XCTAssertEqual(read("a.userdb/CURRENT"), "MANIFEST-1\n")
    // 共用目录整个没了也不丢
    try setData("甲乙", in: folder)
    try fm.removeItem(at: shared)
    XCTAssertThrowsError(try memory.open())
    XCTAssertEqual(words(folder), "甲乙")
  }

  private func spawn(_ arguments: [String]) throws -> pid_t {
    var pid: pid_t = 0
    var argv = arguments.map { strdup($0) } + [nil]
    var environment: [UnsafeMutablePointer<CChar>?] = [nil]
    defer { argv.forEach { free($0) } }
    guard posix_spawn(&pid, arguments[0], nil, nil, &argv, &environment) == 0 else { throw XCTSkip("没能开出另一个进程") }
    return pid
  }
}
