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
  @State private var key = ""
  @State private var hasKey = !AssistantSettings.apiKey.isEmpty
  @State private var message = ""
  @State private var isTesting = false
  @State private var microphone = AVAudioSession.sharedInstance().recordPermission
  @State private var holdSpaceToTalk = AssistantSettings.holdSpaceToTalk
  @State private var recordClipboard = AssistantSettings.recordClipboard
  @State private var baseURL = AssistantSettings.baseURL
  @State private var translateModel = AssistantSettings.translateModel
  @State private var speechModel = AssistantSettings.speechModel
  @State private var streamsSpeech = AssistantSettings.streamsSpeech
  @State private var speechTiming = AssistantSettings.speechTiming
  @State private var picksSpeech = false
  @State private var picksTranslate = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Form {
      Section {
        SecureField(hasKey ? "已保存，要换就在这里填新的" : "粘贴硅基流动的 API Key", text: $key)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button("保存", action: save).disabled(key.isEmpty)
        if hasKey {
          Button(isTesting ? "测试中…" : "测试翻译", action: test).disabled(isTesting)
          Button("删除 Key", role: .destructive) {
            AssistantSettings.saveAPIKey("")
            hasKey = false
            message = "已删除"
          }
        }
        if !message.isEmpty { Text(message).foregroundColor(.secondary) }
      } header: {
        Text("API Key")
      } footer: {
        Text("在 cloud.siliconflow.cn 的「API 密钥」里创建。Key 只存在这台手机的钥匙串里，不会进备份。")
      }

      Section {
        modelRow("语音识别", speechModel) { picksSpeech = true }
          .sheet(isPresented: $picksSpeech) { ModelPickerView(isSpeech: true, model: $speechModel) }
          .onChange(of: speechModel) { AssistantSettings.speechModel = $0 }
        modelRow("翻译", translateModel) { picksTranslate = true }
          .sheet(isPresented: $picksTranslate) { ModelPickerView(isSpeech: false, model: $translateModel) }
          .onChange(of: translateModel) { AssistantSettings.translateModel = $0 }
      } header: {
        Text("模型")
      } footer: {
        if !speechTiming.isEmpty { Text("上次语音：\(speechTiming)") }
      }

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
        Toggle("按住空格说话", isOn: $holdSpaceToTalk)
          .onChange(of: holdSpaceToTalk) { AssistantSettings.holdSpaceToTalk = $0 }
        Toggle("边说边出字", isOn: $streamsSpeech)
          .onChange(of: streamsSpeech) { AssistantSettings.streamsSpeech = $0 }
      } header: {
        Text("语音")
      } footer: {
        Text("边说边出字会在说话时反复识别已经录到的部分，请求次数更多；用按量收费的模型时可以关掉。\n「按住空格说话」打开后，移动光标改为在空格上直接左右滑动。键盘还需要在系统设置里打开「允许完全访问」。")
      }

      Section {
        Toggle("记录复制过的文字", isOn: $recordClipboard)
          .onChange(of: recordClipboard) { AssistantSettings.recordClipboard = $0 }
      } header: {
        Text("剪贴板")
      } footer: {
        Text("最多 50 条，只存在这台手机里。系统若反复询问是否允许粘贴，可在本 App 的系统设置里把「从其他 App 粘贴」改成「允许」。")
      }

      Section("高级") {
        field("服务地址", $baseURL) { AssistantSettings.baseURL = $0 }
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

  private func field(_ title: String, _ text: Binding<String>, save: @escaping (String) -> Void) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.caption).foregroundColor(.secondary)
      TextField(title, text: text)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: text.wrappedValue, perform: save)
    }
  }

  private func save() {
    let status = AssistantSettings.saveAPIKey(key)
    hasKey = !AssistantSettings.apiKey.isEmpty
    message = status == errSecSuccess && hasKey ? "已保存" : "没保存成（系统错误 \(status)）"
    if hasKey { key = "" }
  }

  private func test() {
    isTesting = true
    message = ""
    Task { @MainActor in
      do {
        message = "正常：你好 → " + (try await AssistantClient().translate("你好", to: .english))
      } catch {
        message = "失败：\(error.localizedDescription)"
      }
      isTesting = false
    }
  }
}
