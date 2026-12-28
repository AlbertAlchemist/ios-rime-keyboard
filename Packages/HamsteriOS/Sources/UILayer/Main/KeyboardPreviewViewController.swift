//
//  KeyboardPreviewViewController.swift
//
//  只在调试版里有：把键盘直接放进 App 里显示，给云端自动截图用。
//  启动参数 -preview keys|typing|commit|numbers|edit|clipboard|translate|voice|emoji|assistant
//

#if DEBUG
import HamsterKeyboardKit
import HamsterKit
import UIKit

public final class KeyboardPreviewViewController: UIViewController {
  private let name: String
  private let textView = UITextView()
  private lazy var keyboard = PreviewKeyboard(textView: textView)

  public init(name: String) {
    self.name = name
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override public func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    if name == "assistant" {
      let page = UINavigationController(rootViewController: AssistantSettingsViewController())
      addChild(page)
      page.view.frame = view.bounds
      view.addSubview(page.view)
      page.didMove(toParent: self)
      return
    }
    textView.font = .systemFont(ofSize: 20)
    textView.text = "今天下午三点开会。"
    // 不弹系统键盘，只留光标
    textView.inputView = UIView()
    textView.frame = CGRect(x: 16, y: 80, width: view.bounds.width - 32, height: 200)
    view.addSubview(textView)

    // 真机上键盘后面的灰底由系统画
    let backdrop = UIView()
    backdrop.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.83, blue: 0.86, alpha: 1) }
    addChild(keyboard)
    let board = keyboard.view!
    [backdrop, board].forEach {
      $0.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview($0)
    }
    keyboard.didMove(toParent: self)
    NSLayoutConstraint.activate([
      board.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      board.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      board.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
      backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: board.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  override public func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard name != "assistant" else { return }
    textView.becomeFirstResponder()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.act() }
  }

  private func act() {
    let context = keyboard.keyboardContext
    switch name {
    case "typing": type("nihao")
    case "commit":
      type("nihao")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.type(" ") }
    case "numbers": context.setKeyboardType(.custom(named: "苹果风格符号1"))
    case "edit": context.toolPanel = .edit
    case "clipboard":
      var history = ClipboardHistory()
      ["第一条复制的文字", "https://example.com", "Second line"].forEach { history.add($0) }
      context.toolPanel = .clipboard
    case "translate": context.toolPanel = .translate
    case "voice":
      context.voiceInput.start(holding: false)
      context.toolPanel = .voice
    case "emoji": context.setKeyboardType(.emojis)
    default: break
    }
  }

  private func type(_ text: String) {
    text.forEach { keyboard.insertText(String($0)) }
  }
}

/// 嵌在页面里的键盘，文字直接写进页面上的输入框
private final class PreviewKeyboard: KeyboardInputViewController {
  private let proxy: PreviewProxy

  init(textView: UITextView) {
    proxy = PreviewProxy(textView: textView)
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override var mainTextDocumentProxy: UITextDocumentProxy { proxy }
  override var hasFullAccess: Bool { true }
}

private final class PreviewProxy: NSObject, UITextDocumentProxy {
  private let textView: UITextView
  let documentIdentifier = UUID()

  init(textView: UITextView) { self.textView = textView }

  var documentInputMode: UITextInputMode? { nil }
  var hasText: Bool { textView.hasText }
  var selectedText: String? { textView.selectedTextRange.flatMap(textView.text(in:)).flatMap { $0.isEmpty ? nil : $0 } }

  var documentContextBeforeInput: String? {
    guard let cursor = textView.selectedTextRange?.start else { return nil }
    return textView.textRange(from: textView.beginningOfDocument, to: cursor).flatMap(textView.text(in:))
  }

  var documentContextAfterInput: String? {
    guard let cursor = textView.selectedTextRange?.end else { return nil }
    return textView.textRange(from: cursor, to: textView.endOfDocument).flatMap(textView.text(in:))
  }

  func adjustTextPosition(byCharacterOffset offset: Int) {
    guard let cursor = textView.selectedTextRange?.start,
          let target = textView.position(from: cursor, offset: offset) else { return }
    textView.selectedTextRange = textView.textRange(from: target, to: target)
  }

  func setMarkedText(_ markedText: String, selectedRange: NSRange) {
    textView.setMarkedText(markedText, selectedRange: selectedRange)
  }

  func unmarkText() { textView.unmarkText() }
  func insertText(_ text: String) { textView.insertText(text) }
  func deleteBackward() { textView.deleteBackward() }
}
#endif
