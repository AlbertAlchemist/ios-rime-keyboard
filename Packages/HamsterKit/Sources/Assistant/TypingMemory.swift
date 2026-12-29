//
//  TypingMemory.swift
//
//  键盘正在用的打字记忆（*.userdb）放在键盘自己的目录里。
//
//  放在和 App 共用的目录时，键盘带着它的锁被挂起就会被系统结束（0xDEAD10CC），看起来是「打着字跳回系统键盘」。
//  放在自己的目录里，App 和键盘互不影响，收起后再关掉引擎放开锁。方案、词典这些仍然用共用目录里的，这里只放指过去的链接。
//
//  每次关掉引擎后复制一份回共用目录，App 的部署、同步和备份照旧用那一份。
//

import Darwin
import Foundation

public struct TypingMemory {
  /// App 对共用目录里的打字记忆做了什么。普通的重新部署不用说，键盘接着用自己的
  public enum Notice: String {
    /// 同步过，把同步得到的合并进来
    case merge
    /// 重置过，或者用户选了用 App 里的覆盖，整个换掉
    case replace
  }

  public struct Session {
    /// 给引擎用的用户目录
    public let folder: URL
    /// 要合并进来的同步文件
    public let snapshots: [URL]
    fileprivate let lastNotice: String?
  }

  private let home: URL
  private let shared: URL
  private let notices: URL
  private var fm: FileManager { .default }

  /// home 是键盘自己的目录，shared 是共用的用户目录
  public init(home: URL, shared: URL) {
    self.home = home
    self.shared = shared
    notices = Self.notices(for: shared)
  }

  /// 只给键盘用
  public static let keyboard = TypingMemory(
    home: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TypingMemory", isDirectory: true),
    shared: FileManager.appGroupUserDataDirectoryURL
  )

  // MARK: 打开

  /// 引擎启动前调用，这时本进程不能开着词库。
  ///
  /// 换一个 App 打字常常是另一个键盘进程，旧的可能还开着词库就被挂起了。引擎打不开词库时会去「修复」它，
  /// 所以不碰旧的那份，复制一份新的用；旧进程醒来后看 isCurrent 就知道要换过来。
  public func open() throws -> Session {
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let pending = unseen()
    var snapshots: [URL] = []
    var folder = current()
    if let old = folder, !pending.kinds.contains(.replace) {
      if isBusy(old) { folder = try start(from: old) }
      if pending.kinds.contains(.merge) { snapshots = self.snapshots() }
    } else {
      let old = folder
      folder = try start(from: shared)
      // 换掉的留一份，下次再换时才删
      if let old { try? point("replaced", to: old.lastPathComponent) }
    }
    guard let folder else { throw CocoaError(.fileNoSuchFile) }
    // 换了方案，共用目录里可能多出别的词库
    for name in databases(in: shared) where !fm.fileExists(atPath: folder.appendingPathComponent(name).path) {
      try? copy(shared.appendingPathComponent(name), to: folder.appendingPathComponent(name))
    }
    try link(folder)
    prune()
    return Session(folder: folder, snapshots: snapshots, lastNotice: pending.last)
  }

  /// 该合并的合并完了，这些通知不用再看
  public func finish(_ session: Session) {
    guard let last = session.lastNotice else { return }
    try? Data(last.utf8).write(to: home.appendingPathComponent("seen"), options: .atomic)
  }

  /// 别的键盘进程换过一份以后，手里这份就旧了
  public func isCurrent(_ folder: URL) -> Bool {
    (try? fm.destinationOfSymbolicLink(atPath: home.appendingPathComponent("current").path)) == folder.lastPathComponent
  }

  // MARK: 存回共用目录

  /// 引擎关掉后调用，返回有没有存
  @discardableResult
  public func export(_ folder: URL) throws -> Bool {
    // App 刚重置过，不能再把旧的盖回去
    guard isCurrent(folder), !unseen().kinds.contains(.replace), fm.fileExists(atPath: shared.path) else { return false }
    let parent = shared.deletingLastPathComponent()
    for name in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] where name.hasPrefix(Self.temporary) {
      try? fm.removeItem(at: parent.appendingPathComponent(name))
    }
    for name in databases(in: folder) {
      let new = parent.appendingPathComponent(Self.temporary + UUID().uuidString)
      defer { try? fm.removeItem(at: new) }
      try copy(folder.appendingPathComponent(name), to: new)
      // 一步换好，App 什么时候来读都是完整的
      let target = shared.appendingPathComponent(name)
      let flags = fm.fileExists(atPath: target.path) ? UInt32(RENAME_SWAP) : 0
      guard renamex_np(new.path, target.path, flags) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
    return true
  }

  // MARK: App 发的通知

  /// App 把用户目录复制到共用目录之后调用
  public static func announce(_ notice: Notice, shared: URL = FileManager.appGroupUserDataDirectoryURL) throws {
    let url = notices(for: shared)
    let old = (try? String(contentsOf: url, encoding: .utf8))?.split(separator: "\n").suffix(30).map(String.init) ?? []
    try Data((old + ["\(UUID().uuidString) \(notice.rawValue)"]).joined(separator: "\n").utf8).write(to: url, options: .atomic)
  }

  private static func notices(for shared: URL) -> URL { shared.deletingLastPathComponent().appendingPathComponent("typing-notices.txt") }

  private func unseen() -> (kinds: Set<Notice>, last: String?) {
    let lines = (try? String(contentsOf: notices, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    let seen = try? String(contentsOf: home.appendingPathComponent("seen"), encoding: .utf8)
    let new = lines.firstIndex { $0 == seen }.map { lines[($0 + 1)...] } ?? lines[...]
    return (Set(new.compactMap { $0.split(separator: " ").last.flatMap { Notice(rawValue: String($0)) } }), lines.last)
  }

  /// 同步会把每个词库合并好的结果写在 sync/这台设备/ 下面
  private func snapshots() -> [URL] {
    let text = (try? String(contentsOf: shared.appendingPathComponent("installation.yaml"), encoding: .utf8)) ?? ""
    let id = text.split(whereSeparator: \.isNewline).first { $0.hasPrefix("installation_id:") }?
      .dropFirst("installation_id:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
    guard let id, !id.isEmpty else { return [] }
    let folder = shared.appendingPathComponent("sync").appendingPathComponent(id)
    return ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.path.hasSuffix(".userdb.txt") }
  }

  // MARK: 文件

  private static let temporary = "typing-copy-"
  static var settled: TimeInterval = 60

  private func current() -> URL? { target(of: "current") }

  private func target(of link: String) -> URL? {
    guard let name = try? fm.destinationOfSymbolicLink(atPath: home.appendingPathComponent(link).path) else { return nil }
    let folder = home.appendingPathComponent(name, isDirectory: true)
    return fm.fileExists(atPath: folder.path) ? folder : nil
  }

  private func point(_ link: String, to name: String) throws {
    let new = home.appendingPathComponent("\(link)-\(UUID().uuidString)")
    try fm.createSymbolicLink(atPath: new.path, withDestinationPath: name)
    guard rename(new.path, home.appendingPathComponent(link).path) == 0 else {
      let code = errno
      try? fm.removeItem(at: new)
      throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
  }

  private var folders: [String] { ((try? fm.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0.hasPrefix("data-") } }

  /// 从别处复制出新的一份，复制完才换过去
  private func start(from source: URL) throws -> URL {
    guard fm.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
    let folder = home.appendingPathComponent("data-\(UUID().uuidString)", isDirectory: true)
    do {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      for name in databases(in: source) { try copy(source.appendingPathComponent(name), to: folder.appendingPathComponent(name)) }
      try point("current", to: folder.lastPathComponent)
    } catch {
      try? fm.removeItem(at: folder)
      throw error
    }
    return folder
  }

  private func databases(in folder: URL) -> [String] {
    ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter {
      var isFolder: ObjCBool = false
      return $0.hasSuffix(".userdb") && $0 != ".temp.userdb" && fm.fileExists(atPath: folder.appendingPathComponent($0).path, isDirectory: &isFolder) && isFolder.boolValue
    }
  }

  /// 复制一个词库，不带锁文件。万一正好有人在写，索引和数据对不上就重来
  private func copy(_ source: URL, to target: URL) throws {
    for attempt in 0 ..< 3 {
      try? fm.removeItem(at: target)
      do {
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        for name in try fm.contentsOfDirectory(atPath: source.path) where name != "LOCK" {
          try fm.copyItem(at: source.appendingPathComponent(name), to: target.appendingPathComponent(name))
        }
        let index = target.appendingPathComponent("CURRENT")
        guard fm.fileExists(atPath: index.path) else { return }
        let manifest = try String(contentsOf: index, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard fm.fileExists(atPath: target.appendingPathComponent(manifest).path) else { throw CocoaError(.fileReadCorruptFile) }
        return
      } catch where attempt < 2 {
        usleep(20000)
      } catch {
        try? fm.removeItem(at: target)
        throw error
      }
    }
  }

  /// 有没有别的进程开着。只是正在关的话等一下
  private func isBusy(_ folder: URL) -> Bool {
    for attempt in 0 ..< 4 {
      if attempt > 0 { usleep(50000) }
      if !isLocked(folder) { return false }
    }
    return true
  }

  private func isLocked(_ folder: URL) -> Bool {
    databases(in: folder).contains { name in
      let file = Darwin.open(folder.appendingPathComponent(name).appendingPathComponent("LOCK").path, O_RDWR)
      guard file >= 0 else { return false }
      defer { close(file) }
      var lock = flock()
      lock.l_type = Int16(F_WRLCK)
      lock.l_whence = Int16(SEEK_SET)
      return fcntl(file, F_GETLK, &lock) == 0 && lock.l_type != Int16(F_UNLCK)
    }
  }

  /// 词库以外的都指向共用目录里的
  private func link(_ folder: URL) throws {
    // user.yaml 引擎会自己新建，先指过去
    let wanted = Set(try fm.contentsOfDirectory(atPath: shared.path).filter { !$0.contains(".userdb") } + ["user.yaml"])
    for name in try fm.contentsOfDirectory(atPath: folder.path) where !wanted.contains(name) {
      let old = folder.appendingPathComponent(name)
      if (try? fm.destinationOfSymbolicLink(atPath: old.path)) != nil { try fm.removeItem(at: old) }
    }
    for name in wanted {
      let link = folder.appendingPathComponent(name).path, target = shared.appendingPathComponent(name).path
      let old = try? fm.destinationOfSymbolicLink(atPath: link)
      if old == target { continue }
      if old != nil || fm.fileExists(atPath: link) { try fm.removeItem(atPath: link) }
      try fm.createSymbolicLink(atPath: link, withDestinationPath: target)
    }
  }

  /// 不用了、也没有进程开着的删掉
  private func prune() {
    let kept = ["current", "replaced"].compactMap { target(of: $0)?.lastPathComponent }
    guard !kept.isEmpty else { return }
    for name in folders where !kept.contains(name) {
      let folder = home.appendingPathComponent(name, isDirectory: true)
      // 刚建的可能是别的键盘进程正在复制
      let made = (try? fm.attributesOfItem(atPath: folder.path)[.creationDate]) as? Date
      if !isLocked(folder), Date().timeIntervalSince(made ?? .distantPast) > Self.settled { try? fm.removeItem(at: folder) }
    }
  }
}
