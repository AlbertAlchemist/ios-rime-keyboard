//
//  AssistantSettingsViewController.swift
//
//  翻译与语音的设置页。
//

import AVFoundation
import HamsterKit
import SwiftUI
import UIKit

final class AssistantSettingsViewController: UIHostingController<AssistantSettingsView> {
  init() {
    super.init(rootView: AssistantSettingsView())
    title = "翻译与语音"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct AssistantSettingsView: View {
  @State private var microphone = AVAudioSession.sharedInstance().recordPermission
  @State private var engine = SpeechSettings.engine
  @State private var holdSpaceToTalk = AssistantSettings.holdSpaceToTalk
  @State private var streamsSpeech = AssistantSettings.streamsSpeech
  @State private var speechTiming = AssistantSettings.speechTiming
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    List {
      if microphone != .granted {
        Section { Button("允许使用麦克风", action: askForMicrophone) }
      }

      Section {
        Picker("引擎", selection: $engine) { ForEach(SpeechEngine.allCases, id: \.self) { Text($0.title) } }
          .pickerStyle(.menu)
          .onChange(of: engine) { SpeechSettings.engine = $0 }
        if engine != .siliconflow { AppleSpeechRows() }
        if engine != .apple { ProviderLink(engine: .siliconflow, title: "硅基流动") }
        Toggle("按住空格说话", isOn: $holdSpaceToTalk)
          .onChange(of: holdSpaceToTalk) { AssistantSettings.holdSpaceToTalk = $0 }
        Toggle("边说边出字", isOn: $streamsSpeech)
          .onChange(of: streamsSpeech) { AssistantSettings.streamsSpeech = $0 }
        if !speechTiming.isEmpty { Text("上次：\(speechTiming)").font(.footnote).foregroundColor(.secondary) }
      } header: {
        Text("语音")
      } footer: {
        if engine != .apple {
          Text("录音会发送给硅基流动。")
        } else if !AssistantSettings.apiKey.isEmpty {
          Text("苹果的用不了时，会改用硅基流动。")
        }
      }

      TranslateSection()
    }
    .onChange(of: scenePhase) { _ in
      speechTiming = AssistantSettings.speechTiming
      microphone = AVAudioSession.sharedInstance().recordPermission
    }
  }

  private func askForMicrophone() {
    // 拒绝过的，系统不会再问，只能去系统设置里开
    if microphone == .denied, let url = URL(string: UIApplication.openSettingsURLString) { return UIApplication.shared.open(url) }
    AVAudioSession.sharedInstance().requestRecordPermission { _ in
      DispatchQueue.main.async { microphone = AVAudioSession.sharedInstance().recordPermission }
    }
  }
}
