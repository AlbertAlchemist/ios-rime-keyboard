//
//  SpeechSettings.swift
//
//  语音识别用哪个引擎、说哪种语言。App 里选，键盘里读。
//

import Foundation

public enum SpeechEngine: String, CaseIterable {
  /// 苹果实时出字，松手后换成硅基流动的结果；没网、没 Key 就留下苹果的
  case both
  /// 苹果自带，在手机上识别；用不了时自动改用硅基流动
  case apple
  case siliconflow

  public var title: String {
    switch self {
    case .both: return "苹果＋硅基"
    case .apple: return "苹果本地"
    case .siliconflow: return "硅基流动"
    }
  }

  public var note: String {
    switch self {
    case .both: return "说话时苹果实时出字，松手后录音发到硅基流动，换成更准的结果。没网、没 Key 或等太久，就留下苹果的。"
    case .apple: return "在手机上识别，说着就出字。免费，不联网，不用 Key，需要 iOS 26。用不了时自动改用硅基流动。"
    case .siliconflow: return "录音发到你填的服务商识别，需要 Key 和网络。用哪个模型在下面选。"
    }
  }
}

/// 苹果的识别一次只认一种语言；硅基流动自己会分辨，不看这项
public enum SpeechLanguage: String, CaseIterable {
  case chinese = "zh_CN"
  case english = "en_US"
  case japanese = "ja_JP"

  public var title: String {
    switch self {
    case .chinese: return "中文（可夹英文）"
    case .english: return "英文"
    case .japanese: return "日文"
    }
  }
}

public enum SpeechSettings {
  public static var engine: SpeechEngine {
    get { UserDefaults.hamster.string(forKey: "speech.engine").flatMap(SpeechEngine.init) ?? .both }
    set { UserDefaults.hamster.set(newValue.rawValue, forKey: "speech.engine") }
  }

  public static var language: SpeechLanguage {
    get { UserDefaults.hamster.string(forKey: "speech.language").flatMap(SpeechLanguage.init) ?? .chinese }
    set { UserDefaults.hamster.set(newValue.rawValue, forKey: "speech.language") }
  }
}
