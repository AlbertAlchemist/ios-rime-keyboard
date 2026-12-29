import Foundation
import RimeKit

/// 键盘收起后把输入引擎关掉。
///
/// 引擎开着时锁着共享目录里的词库，键盘带着锁被挂起，系统会强行结束它（0xDEAD10CC），
/// 之后再打字就可能跳回系统键盘。收起后先等一会儿，很快又弹出来就不用重新启动。
final class EngineKeeper {
  static let shared = EngineKeeper()

  /// App 里的预览页不会被挂起，引擎还要用来部署，不归这里管
  var isEnabled = Bundle.main.bundlePath.hasSuffix(".appex")
  var grace: TimeInterval = 10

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
  func suspend(_ user: AnyObject) {
    guard isEnabled else { return }
    lock.lock()
    guard owner == ObjectIdentifier(user) else { return lock.unlock() }
    owner = nil
    let done = DispatchSemaphore(value: 0)
    waiting = done
    lock.unlock()

    let grace = self.grace
    ProcessInfo.processInfo.performExpiringActivity(withReason: "保存并关闭词库") { [weak self] isExpiring in
      // 系统马上要挂起时会带着 true 再叫一次，那时不能再等
      if !isExpiring, done.wait(timeout: .now() + grace) == .success { return }
      self?.close()
      if isExpiring { done.signal() }
    }
  }

  private func close() {
    Rime.shared.exclusively {
      lock.lock()
      let isUsed = owner != nil
      lock.unlock()
      if !isUsed, Rime.shared.isRunning() { Rime.shared.shutdown() }
    }
  }
}
