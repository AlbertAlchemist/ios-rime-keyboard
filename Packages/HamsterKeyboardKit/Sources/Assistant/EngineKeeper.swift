import Foundation
import RimeKit

/// 键盘收起后把输入引擎关掉。
///
/// 这样打字记录及时存好，再复制一份给 App。来不及关就被挂起也没关系，见 TypingMemory。
/// 收起后先等一会儿，很快又弹出来就不用重新启动。
final class EngineKeeper {
  static let shared = EngineKeeper()

  /// App 里的预览页不会被挂起，引擎还要用来部署，不归这里管
  var isEnabled = Bundle.main.bundlePath.hasSuffix(".appex")
  /// 还有没打完的拼音时等久一点，回来能接着打；没有就早点关，少占着锁
  var grace: TimeInterval = 10
  var shortGrace: TimeInterval = 2

  /// 关掉引擎后要做的事
  var closed: (() -> Void)?

  private let lock = NSLock()
  private var owner: ObjectIdentifier?
  private var waiting: DispatchSemaphore?

  /// 键盘在用
  func resume(_ user: AnyObject) {
    lock.lock()
    owner = ObjectIdentifier(user)
    let waiting = self.waiting
    self.waiting = nil
    lock.unlock()
    waiting?.signal()
  }

  /// 键盘收起了。别的键盘已经接手时不管
  func suspend(_ user: AnyObject, isComposing: Bool = true) {
    guard isEnabled else { return }
    lock.lock()
    guard owner == ObjectIdentifier(user) else { return lock.unlock() }
    owner = nil
    let done = DispatchSemaphore(value: 0)
    waiting = done
    lock.unlock()

    let grace = isComposing ? self.grace : min(self.grace, shortGrace)
    note("收起，\(Int(grace)) 秒后关")
    ProcessInfo.processInfo.performExpiringActivity(withReason: "保存并关闭词库") { [weak self] isExpiring in
      // 系统马上要挂起时会带着 true 再叫一次，那时不能再等
      if !isExpiring, done.wait(timeout: .now() + grace) == .success { return }
      if isExpiring { self?.note("系统要挂起，马上关") }
      self?.close()
      if isExpiring { done.signal() }
    }
  }

  private func close() {
    Rime.shared.exclusively {
      lock.lock()
      let isUsed = owner != nil
      lock.unlock()
      if !isUsed, Rime.shared.isRunning() {
        note("开始关")
        Rime.shared.shutdown()
        note("关好了")
        closed?()
      }
    }
  }

  // MARK: 记录

  /// 查键盘为什么被系统结束用的：只记开关词库的时间和锁的状态，不记打了什么。留在键盘自己的目录里，不会上传
  var diary = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("engine.log")
  private let diaryQueue = DispatchQueue(label: "engine.diary")
  private static let clock: DateFormatter = {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "MM-dd HH:mm:ss.SSS"
    return format
  }()

  func note(_ text: String) {
    guard isEnabled, let diary else { return }
    let time = Date()
    diaryQueue.sync {
      let line = Data("\(Self.clock.string(from: time)) [\(getpid())] \(text)\n".utf8)
      let size = (try? FileManager.default.attributesOfItem(atPath: diary.path)[.size] as? Int) ?? 0
      guard size > 0, size < 200_000, let file = try? FileHandle(forWritingTo: diary) else {
        try? line.write(to: diary)
        return
      }
      defer { try? file.close() }
      _ = try? file.seekToEnd()
      try? file.write(contentsOf: line)
    }
  }
}
