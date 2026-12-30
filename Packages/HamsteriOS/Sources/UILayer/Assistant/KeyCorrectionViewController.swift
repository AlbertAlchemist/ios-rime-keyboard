//
//  KeyCorrectionViewController.swift
//
//  按键纠错和直接手写的开关。
//

import HamsterKit
import SwiftUI
import UIKit

final class KeyCorrectionViewController: UIHostingController<KeyCorrectionView> {
  init() {
    super.init(rootView: KeyCorrectionView())
    title = "纠错与手写"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct KeyCorrectionView: View {
  @State private var corrects = AssistantSettings.suggestsNeighborKeys
  @State private var automatic = AssistantSettings.autoCorrects
  @State private var writes = AssistantSettings.writesOnKeys

  var body: some View {
    List {
      Section {
        Toggle("打错时给出改好的", isOn: $corrects)
          .onChange(of: corrects) { AssistantSettings.suggestsNeighborKeys = $0 }
        Toggle("按空格直接用改好的", isOn: $automatic)
          .onChange(of: automatic) { AssistantSettings.autoCorrects = $0 }
          .disabled(!corrects)
      } footer: {
        Text("改得不对时，马上按删除就变回原来的。")
      }

      Section {
        Toggle("键盘上直接手写", isOn: $writes)
          .onChange(of: writes) { AssistantSettings.writesOnKeys = $0 }
      } footer: {
        if #available(iOS 27.0, *) {} else { Text("需要 iOS 27。") }
      }
    }
  }
}
