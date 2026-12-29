//
//  AppleKeyHaptics.swift
//
//  苹果自带键盘的按键震动。系统里有一套按机型调好的震动模板，苹果键盘用的就是它们；
//  这里取同一份模板来播放。取不到或放不了时，退回普通的轻震。
//

import CoreHaptics
import UIKit

public final class AppleKeyHaptics {
  public static let shared = AppleKeyHaptics()

  enum Kind: String {
    /// 打字的键
    case text = "KeyboardInputText"
    /// 删除、切换之类
    case other = "KeyboardOther"
  }

  private let queue = DispatchQueue(label: "apple-key-haptics", qos: .userInteractive)
  private var engine: CHHapticEngine?
  private var players: [Kind: CHHapticPatternPlayer] = [:]
  private var failure: String?
  private let fallback = UIImpactFeedbackGenerator(style: .light)
  /// 皮肤调的强弱
  private var strength: Float = 1
  /// 皮肤自己配的震动，nil 用苹果键盘的模板
  private var sharpness: Float?

  public func tune(strength: Double?, sharpness: Double?) {
    queue.async {
      self.strength = Float(min(max(strength ?? 1, 0), 1))
      let sharpness = sharpness.map { Float(min(max($0, 0), 1)) }
      guard self.sharpness != sharpness else { return }
      self.sharpness = sharpness
      self.release()
    }
  }

  /// 现在用的是哪一种，给人看
  public var status: String {
    queue.sync { failure.map { "通用轻震（\($0)）" } ?? (engine == nil ? "还没启动" : "苹果键盘模板") }
  }

  /// 提前启动，第一下才不会慢
  public func prepare() {
    queue.async { _ = self.start() }
  }

  func play(_ kind: Kind) {
    queue.async {
      if self.start(), let player = self.players[kind] {
        do {
          // 苹果的强度在 0.9 到 1 之间轻微浮动，不是每下都一样
          let intensity = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: .random(in: 0.9 ... 1) * self.strength, relativeTime: 0)
          try player.sendParameters([intensity], atTime: CHHapticTimeImmediate)
          try player.start(atTime: CHHapticTimeImmediate)
          return
        } catch {
          // 引擎可能刚被系统停掉，下一次重新建
          self.release()
        }
      }
      let strength = CGFloat(self.strength)
      DispatchQueue.main.async { self.fallback.impactOccurred(intensity: strength) }
    }
  }

  private func release() {
    engine = nil
    players = [:]
  }

  /// 在 queue 上调用。引擎已经在运行时几乎不花时间
  private func start() -> Bool {
    guard failure == nil else { return false }
    do {
      if engine == nil {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return fail("这台设备不支持") }
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        engine.resetHandler = { [weak self] in self?.queue.async { self?.release() } }
        for kind in [Kind.text, .other] {
          guard let pattern = sharpness.flatMap({ Self.pattern(sharpness: $0) }) ?? Self.pattern(kind) else { return fail("没有找到模板") }
          players[kind] = try engine.makePlayer(with: pattern)
        }
        self.engine = engine
      }
      try engine?.start()
      return true
    } catch {
      release()
      return fail("启动失败 \((error as NSError).code)")
    }
  }

  private func fail(_ reason: String) -> Bool {
    failure = reason
    return false
  }

  /// 键盘重新出现时再给一次机会
  public func retry() {
    queue.async { self.failure = nil }
    prepare()
  }

  private static func pattern(sharpness: Float) -> CHHapticPattern? {
    try? CHHapticPattern(events: [CHHapticEvent(eventType: .hapticTransient, parameters: [
      CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
      CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
    ], relativeTime: 0)], parameters: [])
  }

  private static func pattern(_ kind: Kind) -> CHHapticPattern? {
    let selector = NSSelectorFromString("patternForKey:error:")
    let type: AnyObject = CHHapticPattern.self
    guard type.responds(to: selector) else { return nil }
    return type.perform(selector, with: kind.rawValue, with: nil)?.takeUnretainedValue() as? CHHapticPattern
  }
}
