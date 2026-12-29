@testable import HamsterKeyboardKit
import HamsterKit
@testable import RimeKit
import XCTest
import ZIPFoundation

/// 用真的引擎走一遍：打字记忆在键盘自己的目录里，App 部署、同步、重置之后都对
@MainActor
final class TypingMemoryEngineTest: XCTestCase {
  private let files = FileManager.default

  func testMemorySurvives() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let zips = ["SharedSupport", "wanxiang-mini"].map { root.appendingPathComponent("Resources/SharedSupport/\($0).zip") }
    try XCTSkipUnless(zips.allSatisfy { files.fileExists(atPath: $0.path) }, "先运行 make schema")
    let work = files.temporaryDirectory.appendingPathComponent("TypingMemory-\(UUID().uuidString)")
    let support = work.appendingPathComponent("Shared"), app = work.appendingPathComponent("App/Rime")
    let group = work.appendingPathComponent("Group/Rime"), home = work.appendingPathComponent("Keyboard")
    for (zip, folder) in zip(zips, [support, app]) {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try files.unzipItem(at: zip, to: folder, pathEncoding: .utf8)
    }
    let keeper = EngineKeeper.shared, saved = (keeper.isEnabled, keeper.grace, keeper.diary)
    let diary = work.appendingPathComponent("engine.log")
    keeper.isEnabled = true
    keeper.grace = 0.1
    keeper.diary = diary
    defer {
      (keeper.isEnabled, keeper.grace, keeper.diary) = saved
      keeper.closed = nil
      Rime.shared.shutdown()
      try? files.removeItem(at: work)
    }
    func traits(_ user: URL) -> IRimeTraits { Rime.createTraits(sharedSupportDir: support.path, userDataDir: user.path) }
    /// App 部署完把整个目录复制到共用目录
    func publish() throws {
      try? files.removeItem(at: group)
      try files.createDirectory(at: group.deletingLastPathComponent(), withIntermediateDirectories: true)
      try files.copyItem(at: app, to: group)
    }
    Rime.shared.start(traits(app), maintenance: true, fullCheck: true)
    let id = try XCTUnwrap(Rime.shared.getSchemas().map(\.schemaId).first { ["rime_frost", "wanxiang"].contains($0) })
    Rime.shared.shutdown()
    try publish()

    func context(_ user: URL, _ memory: TypingMemory?) -> RimeContext {
      let rime = RimeContext()
      rime.currentSchema = RimeSchema(schemaId: id, schemaName: id)
      rime.makeTraits = { _ in traits(user) }
      rime.memory = memory
      rime.opensEngine = true
      rime.setMaximumNumberOfCandidateWords(200)
      return rime
    }
    func knows(_ word: String, _ keys: String, _ rime: RimeContext) -> Bool {
      rime.reset()
      keys.forEach { _ = rime.tryHandleInputText(String($0)) }
      defer { rime.reset() }
      return rime.suggestions.contains { $0.text == word }
    }
    func learn(_ word: String, _ rime: RimeContext) {
      _ = rime.tryHandleInputText("n")
      rime.reset()
      rime.unlearned = [word]
      rime.learnNow()
    }
    func close(_ rime: RimeContext) async throws {
      keeper.suspend(rime)
      for _ in 0 ..< 40 where rime.isRunning { try await Task.sleep(nanoseconds: 50_000_000) }
      Rime.shared.exclusively {}
      XCTAssertFalse(rime.isRunning)
    }
    let memory = TypingMemory(home: home, shared: group)
    let keyboard = context(group, memory)

    // 打字时只锁着词库，收起后一个锁都不剩，不然系统会结束键盘
    XCTAssertFalse(knows("垟弘", "yanghong", keyboard))
    learn("垟弘", keyboard)
    XCTAssertTrue(knows("垟弘", "yanghong", keyboard))
    let locks = try heldLocks()
    XCTAssertFalse(locks.isEmpty)
    XCTAssertEqual(locks.filter { !$0.contains("/Keyboard/data-") }, [])
    try await close(keyboard)
    XCTAssertEqual(try heldLocks(), [])

    // 存回共用目录的是完整能用的
    let copy = work.appendingPathComponent("Copy")
    try files.copyItem(at: group, to: copy)
    let reader = context(copy, nil)
    XCTAssertTrue(knows("垟弘", "yanghong", reader))
    Rime.shared.shutdown()

    // App 用部署前的旧副本盖掉共用目录，不丢
    try publish()
    XCTAssertTrue(knows("垟弘", "yanghong", keyboard))
    try await close(keyboard)
    // 多开关几次，看打开要多久
    for _ in 0 ..< 5 {
      XCTAssertTrue(knows("垟弘", "yanghong", keyboard))
      try await close(keyboard)
    }

    // App 里同步出新词，两边的都在
    let other = context(app, nil)
    learn("垟京", other)
    XCTAssertTrue(knows("垟京", "yangjing", other))
    Rime.shared.shutdown()
    Rime.shared.start(traits(app), maintenance: true, fullCheck: true)
    XCTAssertTrue(Rime.shared.API().syncUserData())
    Rime.shared.shutdown()
    try publish()
    try TypingMemory.announce(.merge, shared: group)
    XCTAssertTrue(knows("垟京", "yangjing", keyboard), "同步来的词没合并进来")
    XCTAssertTrue(knows("垟弘", "yanghong", keyboard), "合并把原来的弄丢了")

    // 没关好就被结束：不存回去，下次打开也还在
    learn("垟晶", keyboard)
    keeper.closed = nil
    Rime.shared.shutdown()
    XCTAssertTrue(knows("垟晶", "yangjing", keyboard))

    // 重置就是真的清空
    try await close(keyboard)
    try files.removeItem(at: app)
    try files.createDirectory(at: app, withIntermediateDirectories: true)
    try files.unzipItem(at: zips[1], to: app, pathEncoding: .utf8)
    Rime.shared.start(traits(app), maintenance: true, fullCheck: true)
    Rime.shared.shutdown()
    try publish()
    try TypingMemory.announce(.replace, shared: group)
    XCTAssertFalse(knows("垟弘", "yanghong", keyboard))

    let notes = try String(contentsOf: diary, encoding: .utf8)
    print("[Memory]\n\(notes)[End]")
    XCTAssertFalse(notes.contains("打不开") || notes.contains("没存回去") || notes.contains("垟"))
  }

  /// 本进程还锁着的文件。自己的锁自己查不到，要请另一个进程来看
  private func heldLocks() throws -> [String] {
    let paths = Set((0 ..< 1024).compactMap { descriptor -> String? in
      var path = [CChar](repeating: 0, count: Int(MAXPATHLEN)), info = stat()
      guard fstat(Int32(descriptor), &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            fcntl(Int32(descriptor), F_GETPATH, &path) == 0 else { return nil }
      return String(cString: path)
    })
    let output = files.temporaryDirectory.appendingPathComponent("locks-\(UUID().uuidString)")
    defer { try? files.removeItem(at: output) }
    // macOS 的 struct flock：起点、长度、进程号、类型、基准
    let script = #"open(my $r, ">", shift) or die; for (@ARGV) { open(my $f, "<", $_) or next; my $l = pack("qqlss", 0, 0, 0, 3, 0); fcntl($f, 7, $l) or next; print $r "$_\n" if (unpack("qqlss", $l))[3] != 2 && (unpack("qqlss", $l))[2] == getppid() } print $r "done\n""#
    var arguments = (["/usr/bin/perl", "-e", script, output.path] + paths).map { strdup($0) } + [nil]
    defer { arguments.forEach { free($0) } }
    var child = pid_t()
    guard posix_spawn(&child, "/usr/bin/perl", nil, nil, &arguments, nil) == 0 else { throw XCTSkip("开不出另一个进程") }
    waitpid(child, nil, 0)
    var lines = try String(contentsOf: output, encoding: .utf8).split(separator: "\n").map(String.init)
    XCTAssertEqual(lines.popLast(), "done")
    return lines
  }
}
