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
  @State private var holdSpaceToTalk = AssistantSettings.holdSpaceToTalk
  @State private var recordClipboard = AssistantSettings.recordClipboard
  @State private var speechModel = AssistantSettings.speechModel
  @State private var streamsSpeech = AssistantSettings.streamsSpeech
  @State private var speechTiming = AssistantSettings.speechTiming
  @State private var picksSpeech = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Form {
      TranslateSection()

      Section {
        switch microphone {
        case .granted:
          Label("麦克风已允许", systemImage: "checkmark.circle.fill").foregroundColor(.green)
        case .denied:
          Button("麦克风被拒绝，去系统设置打开") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
          }
        default:
          Button("允许使用麦克风") {
            AVAudioSession.sharedInstance().requestRecordPermission { _ in
              DispatchQueue.main.async { microphone = AVAudioSession.sharedInstance().recordPermission }
            }
          }
        }
        SpeechEngineView()
        modelRow("硅基流动用的模型", speechModel) { picksSpeech = true }
          .sheet(isPresented: $picksSpeech) { ModelPickerView(isSpeech: true, model: $speechModel) }
          .onChange(of: speechModel) { AssistantSettings.speechModel = $0 }
        Toggle("按住空格说话", isOn: $holdSpaceToTalk)
          .onChange(of: holdSpaceToTalk) { AssistantSettings.holdSpaceToTalk = $0 }
        Toggle("边说边出字", isOn: $streamsSpeech)
          .onChange(of: streamsSpeech) { AssistantSettings.streamsSpeech = $0 }
      } header: {
        Text("语音")
      } footer: {
        Text("只用硅基流动时，边说边出字会在说话时反复识别已经录到的部分，请求次数更多；用按量收费的模型时可以关掉。\n「按住空格说话」打开后，移动光标改为在空格上直接左右滑动。键盘还需要在系统设置里打开「允许完全访问」。" + (speechTiming.isEmpty ? "" : "\n上次语音：\(speechTiming)"))
      }

      Section {
        Toggle("记录复制过的文字", isOn: $recordClipboard)
          .onChange(of: recordClipboard) { AssistantSettings.recordClipboard = $0 }
      } header: {
        Text("剪贴板")
      } footer: {
        Text("最多 50 条，只存在这台手机里。系统若反复询问是否允许粘贴，可在本 App 的系统设置里把「从其他 App 粘贴」改成「允许」。")
      }
    }
    .onChange(of: scenePhase) { _ in
      speechTiming = AssistantSettings.speechTiming
      microphone = AVAudioSession.sharedInstance().recordPermission
    }
  }

  private func modelRow(_ title: String, _ name: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.caption).foregroundColor(.secondary)
        Text(name).foregroundColor(.primary)
      }
    }
  }
}
