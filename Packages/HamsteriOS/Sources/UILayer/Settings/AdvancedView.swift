//
//  AdvancedView.swift
//
//  平时用不到的几页。
//

import SwiftUI
import UIKit

final class AdvancedViewController: UIHostingController<AdvancedView> {
  init() {
    super.init(rootView: AdvancedView())
    title = "高级"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct AdvancedView: View {
  var body: some View {
    List {
      PageRow(title: "RIME", page: .rime)
      PageRow(title: "文件管理", page: .finder)
      PageRow(title: "Wi‑Fi 传文件", page: .uploadInputSchema)
    }
  }
}
