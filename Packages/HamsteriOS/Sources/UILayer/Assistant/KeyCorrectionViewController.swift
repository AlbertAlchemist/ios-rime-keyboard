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
    title = "按键纠错"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct KeyCorrectionView: View {
  @State private var corrects = AssistantSettings.suggestsNeighborKeys
  @State private var automatic = AssistantSettings.autoCorrects
  @State private var writes = AssistantSettings.writesOnKeys

  var body: some View {
    Form {
      Section {
        Toggle("打错时给出改好的", isOn: $corrects)
          .onChange(of: corrects) { AssistantSettings.suggestsNeighborKeys = $0 }
        Toggle("按空格直接用改好的", isOn: $automatic)
          .onChange(of: automatic) { AssistantSettings.autoCorrects = $0 }
          .disabled(!corrects)
      } footer: {
        Text("""
        按偏到旁边的键时，把整串和词表放在一起看，找出你想打的。中文全拼 26 键和英文都管，英文还会改打反、多打、少打的字母，补上 don't 的撇号。

        有底色的那个就是按空格会上屏的。改得不对，马上按一下删除就变回原来打的，这一串以后不再改。

        每个键都按得很正、只打声母的简拼、自己常打的英文单词，都不动。
        """)
      }

      Section {
        Toggle("键盘上直接手写", isOn: $writes)
          .onChange(of: writes) { AssistantSettings.writesOnKeys = $0 }
      } footer: {
        Text("在字母键上划一长笔就开始手写，停笔后自动识别上屏；轻点仍是打字。需要 iOS 27。")
      }

      Section {} footer: {
        Text("改动马上生效，不用重新部署。")
      }
    }
  }
}
