//
//  KeyboardFeedbackViewModel.swift
//
//
//  Created by morse on 14/7/2023.
//

import Combine
import HamsterKeyboardKit
import HamsterKit
import OSLog
import UIKit

public class KeyboardFeedbackViewModel {
  // MARK: properties

  public var enableKeySounds: Bool {
    get {
      HamsterAppDependencyContainer.shared.configuration.keyboard?.enableKeySounds ?? false
    }
    set {
      HamsterAppDependencyContainer.shared.configuration.keyboard?.enableKeySounds = newValue
      HamsterAppDependencyContainer.shared.applicationConfiguration.keyboard?.enableKeySounds = newValue
    }
  }

  public var enableHapticFeedback: Bool {
    get {
      HamsterAppDependencyContainer.shared.configuration.keyboard?.enableHapticFeedback ?? false
    }
    set {
      HamsterAppDependencyContainer.shared.configuration.keyboard?.enableHapticFeedback = newValue
      HamsterAppDependencyContainer.shared.applicationConfiguration.keyboard?.enableHapticFeedback = newValue
    }
  }

  public let hapticFeedbackStateSubject = PassthroughSubject<Bool, Never>()
  public var hapticFeedbackStatePublished: AnyPublisher<Bool, Never> {
    hapticFeedbackStateSubject.eraseToAnyPublisher()
  }

  public var hapticFeedbackIntensity: Int {
    get {
      if AssistantSettings.usesAppleHaptics { return HapticIntensity.apple.rawValue }
      return HamsterAppDependencyContainer.shared.configuration.keyboard?.hapticFeedbackIntensity ?? 2
    }
    set {
      AssistantSettings.usesAppleHaptics = newValue == HapticIntensity.apple.rawValue
      guard newValue != HapticIntensity.apple.rawValue else { return }
      HamsterAppDependencyContainer.shared.configuration.keyboard?.hapticFeedbackIntensity = newValue
      HamsterAppDependencyContainer.shared.applicationConfiguration.keyboard?.hapticFeedbackIntensity = newValue
    }
  }

  lazy var soundSetting = SettingItemModel(
    text: "按键音",
    type: .toggle,
    toggleValue: { [unowned self] in enableKeySounds },
    toggleHandled: { [unowned self] in enableKeySounds = $0 }
  )

  lazy var hapticSetting = SettingItemModel(
    text: "按键震动",
    type: .toggle,
    toggleValue: { [unowned self] in enableHapticFeedback },
    toggleHandled: { [unowned self] in
      enableHapticFeedback = $0
      hapticFeedbackStateSubject.send($0)
    }
  )

  lazy var intensitySetting = SettingItemModel(
    text: "强度",
    type: .pullDown,
    textValue: { [unowned self] in HapticIntensity(rawValue: hapticFeedbackIntensity)?.text ?? "" },
    pullDownMenuActionsBuilder: { [unowned self] in
      HapticIntensity.allCases.map { intensity in
        UIAction(title: intensity.text, state: intensity.rawValue == hapticFeedbackIntensity ? .on : .off) { [unowned self] _ in
          changeHaptic(intensity)
        }
      }
    }
  )

  // MARK: methods

  init() {}

  /// 选好后震一下，让人感觉到是哪一种
  private func changeHaptic(_ intensity: HapticIntensity) {
    Logger.statistics.debug("change haptic: \(intensity.rawValue)")
    hapticFeedbackIntensity = intensity.rawValue
    StandardHapticFeedbackEngine.shared.trigger(intensity.hapticFeedback())
    hapticFeedbackStateSubject.send(true)
  }
}
