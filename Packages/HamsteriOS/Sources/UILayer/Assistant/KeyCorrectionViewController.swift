//
//  KeyCorrectionViewController.swift
//
//  按键纠错的两个开关。
//

import HamsterKit
import SwiftUI
import UIKit

final class KeyCorrectionViewController: UIHostingController<KeyCorrectionView> {
  init() {
    super.init(rootView: KeyCorrectionView())
    title = "按键纠错"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct KeyCorrectionView: View {
  @State private var adjusts = AssistantSettings.adjustsKeyArea
  @State private var writes = AssistantSettings.writesOnKeys
  @State private var suggests = AssistantSettings.suggestsNeighborKeys

  var body: some View {
    Form {
      Section {
        Toggle("调整触控范围", isOn: $adjusts)
          .onChange(of: adjusts) { AssistantSettings.adjustsKeyArea = $0 }
      } footer: {
        Text("手指落在两个键的交界处时，按正在打的拼音判断想按哪个。比如打了 nih，按在 a 和 s 中间会算作 a。按在键中间的不受影响。")
      }

      Section {
        Toggle("邻键候选", isOn: $suggests)
          .onChange(of: suggests) { AssistantSettings.suggestsNeighborKeys = $0 }
      } footer: {
        Text("打出来的不成拼音，而且有按偏的键时，把换成旁边那个键的结果排在首选后面。首选不变，也不会自动上屏。")
      }

      Section {
        Toggle("键盘上直接手写", isOn: $writes)
          .onChange(of: writes) { AssistantSettings.writesOnKeys = $0 }
      } footer: {
        Text("在字母键上划一长笔就开始手写，停笔后自动识别上屏；轻点仍是打字。需要 iOS 27。")
      }

      Section {} footer: {
        Text("前两项只用于全拼 26 键。改动马上生效，不用重新部署。")
      }
    }
  }
}
