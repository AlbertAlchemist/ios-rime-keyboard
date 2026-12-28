//
//  KeyboardPreviewViewController.swift
//
//  只在调试版里有：把键盘直接放进 App 里显示，给云端自动截图用。
//  启动参数 -preview keys|typing|edit|clipboard|translate|voice|emoji
//

#if DEBUG
import HamsterKeyboardKit
import HamsterKit
import UIKit

public final class KeyboardPreviewViewController: UIViewController {
  private let name: String
  private let textView = PreviewTextView()

  public init(name: String) {
    self.name = name
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override public func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    textView.font = .systemFont(ofSize: 20)
    textView.text = "今天下午三点开会。"
    textView.frame = view.bounds.inset(by: UIEdgeInsets(top: 80, left: 16, bottom: 400, right: 16))
    view.addSubview(textView)
  }

  override public func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    textView.becomeFirstResponder()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.act() }
  }

  private func act() {
    let keyboard = textView.keyboard
    switch name {
    case "typing": "nihao".forEach { keyboard.insertText(String($0)) }
    case "edit": keyboard.keyboardContext.toolPanel = .edit
    case "clipboard":
      var history = ClipboardHistory()
      ["第一条复制的文字", "https://example.com", "Second line"].forEach { history.add($0) }
      keyboard.keyboardContext.toolPanel = .clipboard
    case "translate": keyboard.keyboardContext.toolPanel = .translate
    case "voice":
      keyboard.keyboardContext.voiceInput.start(holding: false)
      keyboard.keyboardContext.toolPanel = .voice
    case "emoji": keyboard.keyboardContext.setKeyboardType(.emojis)
    default: break
    }
  }
}

private final class PreviewTextView: UITextView {
  let keyboard = KeyboardInputViewController()
  override var inputViewController: UIInputViewController? { keyboard }
}
#endif
