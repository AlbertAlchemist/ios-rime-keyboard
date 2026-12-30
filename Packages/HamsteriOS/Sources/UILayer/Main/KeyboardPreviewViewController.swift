//
//  KeyboardPreviewViewController.swift
//
//  只在调试版里有：把键盘直接放进 App 里显示，给云端自动截图用。
//  启动参数 -preview keys|typing|commit|expand|busy|numbers|more|edit|clipboard|translate|voice|emoji|assistant|toolbar|custom|custom-more|live|live-send|live-style|debug|correction|typo|typo-sentence|typo-english|typo-english-done|typo-english-undo|mcp|language|language-on|language-off|all-tools
//

#if DEBUG
import HamsterKeyboardKit
import HamsterKit
import SwiftUI
import UIKit

public final class KeyboardPreviewViewController: UIViewController {
  private static let pages: [String: () -> UIViewController] = [
    "assistant": { AssistantSettingsViewController() }, "toolbar": { ToolbarItemsViewController() }, "debug": { LiveStyleViewController() }, "correction": { KeyCorrectionViewController() },
    "mcp": { MCPViewController() }, "language": { LanguageModelViewController() }, "language-on": { LanguageModelViewController() }, "language-off": { LanguageModelViewController() },
    "font": { FontViewController() }, "skin": { SkinViewController() }, "skin-editor": { SkinEditorViewController(id: SkinStore.current ?? "") }, "colors": { ColorSchemeViewController() }, "update": { AutoUpdateViewController() },
    "mcp-claude": { UIHostingController(rootView: MCPClientView(client: .claude, url: "http://192.168.1.2:47866/mcp")) }, "mcp-antigravity": { UIHostingController(rootView: MCPClientView(client: .antigravity, url: "http://192.168.1.2:47866/mcp")) },
    "fonts-chinese": { UIHostingController(rootView: FontListView(isChinese: true)) }, "fonts-english": { UIHostingController(rootView: FontListView(isChinese: false)) }, "colors-light": { UIHostingController(rootView: ColorListView(isDark: false) {}) },
    "skin-background": { UIHostingController(rootView: BackgroundPage(model: SkinEditor(id: SkinStore.current ?? ""))) }, "skin-colors": { UIHostingController(rootView: ColorPage(model: SkinEditor(id: SkinStore.current ?? ""))) },
    "skin-keys": { UIHostingController(rootView: ShapePage(model: SkinEditor(id: SkinStore.current ?? ""))) }, "skin-single": { UIHostingController(rootView: KeyListPage(model: SkinEditor(id: SkinStore.current ?? ""))) }, "skin-feel": { UIHostingController(rootView: FeelPage(model: SkinEditor(id: SkinStore.current ?? ""))) },
    "provider": { UIHostingController(rootView: ProviderView(engine: .siliconflow)) },
  ]
  private let name: String
  private let textView = UITextView()
  private lazy var keyboard = PreviewKeyboard(textView: textView)

  public init(name: String) {
    self.name = name
    LiveStyle.saved = nil
    LiveStyle.isEnabled = name == "live-style"
    LiveStyle.address = "127.0.0.1"
    Self.prepareAppearance()
    AssistantSettings.toolbarItems = name == "all-tools" ? KeyboardTool.allCases : name.hasPrefix("custom") ? [.script, .voice, .translate, .clipboard, .dismiss] : KeyboardTool.standard
    if name == "mcp" {
      // 自动测试要拿令牌连进来。只在调试版里有
      AssistantSettings.mcpEnabled = true
      MCPService.shared.refresh()
      try? AssistantSettings.mcpToken.write(to: FileManager.sandboxDirectory.appendingPathComponent("mcp-token-debug.txt"), atomically: true, encoding: .utf8)
    }
    super.init(nibName: nil, bundle: nil)
  }

  /// 启动参数 -skin 名字、-font 编号、-mode light|dark。样本皮肤「晚霞」当场画一张背景
  private static func prepareAppearance() {
    let options = UserDefaults.standard
    if options.string(forKey: "skin") == "晚霞" {
      let size = CGSize(width: 1200, height: 900)
      let picture = UIGraphicsImageRenderer(size: size).image { context in
        let colors = [UIColor(red: 0.16, green: 0.2, blue: 0.45, alpha: 1), UIColor(red: 0.93, green: 0.5, blue: 0.45, alpha: 1), UIColor(red: 1, green: 0.82, blue: 0.55, alpha: 1)].map(\.cgColor)
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.6, 1])!
        context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 1).setFill()
        context.cgContext.fillEllipse(in: CGRect(x: 760, y: 420, width: 220, height: 220))
      }
      try? SkinStarter.save(picture, as: "晚霞")
    }
    SkinStore.current = options.string(forKey: "skin")
    KeyboardFonts.selected = options.string(forKey: "font")
    AppearanceMode.current = options.string(forKey: "mode").flatMap(AppearanceMode.init) ?? .automatic
    KeyFont.shared.start()
    // 没下载的字体就像点了它一样去下载
    if let font = options.string(forKey: "font") { KeyFont.shared.choose(font) }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override public func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    if let make = Self.pages[name] {
      let page = UINavigationController(rootViewController: make())
      addChild(page)
      page.view.frame = view.bounds
      view.addSubview(page.view)
      page.didMove(toParent: self)
      // 自动测试真的开关一次
      if name.hasPrefix("language-") { Task { await LanguageModelSwitch.shared.set(name == "language-on") } }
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
    if name == "busy" {
      // 模仿真机：App 的内容从键盘后面透上来
      let chat = UILabel(frame: view.bounds)
      chat.numberOfLines = 0
      chat.font = .boldSystemFont(ofSize: 22)
      chat.textColor = .systemIndigo
      chat.text = String(repeating: "后面的聊天内容会透上来，挡住候选词。", count: 40)
      view.addSubview(chat)
      backdrop.alpha = 0.35
    }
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
    guard Self.pages[name] == nil else { return }
    textView.becomeFirstResponder()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.act() }
  }

  private func act() {
    let context = keyboard.keyboardContext
    // 刚打过英文的话键盘会接着英文，截图要固定
    if keyboard.rimeContext.asciiMode != name.hasPrefix("typo-english") { keyboard.rimeContext.switchEnglishChinese() }
    switch name {
    case "typing", "busy": type("nihao")
    case "typo":
      // 想打 nihao，a 按到了 s 上
      keyboard.simulatePresses([("n", 0), ("i", 0), ("h", 0), ("s", -0.48), ("o", 0)])
    case "typo-sentence":
      // 想打 women mingtian qu chifan，按偏了三下
      keyboard.simulatePresses("womenmingtianquchifan".enumerated().map { index, letter in
        index == 4 ? ("b", 0.48) : index == 10 ? ("u", 0.48) : index == 18 ? ("g", -0.48) : (letter, 0)
      })
    case "typo-english", "typo-english-done", "typo-english-undo":
      keyboard.simulatePresses([("t", 0), ("o", 0), ("m", 0), ("o", 0), ("r", 0), ("r", 0), ("p", -0.48), ("w", 0)])
      guard name != "typo-english" else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in _ = self?.keyboard.insertText(" ") }
      guard name == "typo-english-undo" else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.keyboard.deleteBackward() }
    case "expand":
      type("nihao")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { context.candidatesViewState = .expand }
    case "apple":
      // 用真的模型，模拟器借电脑的 Apple 智能
      AssistantSettings.usesAppleJudge = true
      textView.text = "我姐姐刚下飞机，"
      keyboard.rimeContext.calibratorPrepare()
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.type("tashuoyoudianlei") }
    case "apple-initials", "apple-used", "apple-new":
      // 只打声母：真的模型；挑中的排在自己选过的几个后面；都没选过时放第二
      AssistantSettings.usesAppleJudge = true
      textView.text = "你饿不饿，我们先去"
      if name == "apple-used" { keyboard.simulateJudge(used: ["吃饭": 6, "出发": 5, "充分": 3, "处罚": 3, "成分": 3, "采访": 4, "惩罚": 3], for: "cf") }
      if name == "apple-new" { keyboard.simulateJudge(used: [:], for: "cf") }
      keyboard.rimeContext.calibratorPrepare()
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.type("cf") }
    case "arrange", "arrange-moved", "arrange-expand":
      // 打 w：整理中；把第三个拖到第一个并整理好；展开后整理
      type("w")
      if name == "arrange-expand" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { context.candidatesViewState = .expand } }
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
        guard let self = self else { return }
        if self.name == "arrange-moved" {
          self.keyboard.simulateArranging(moving: (4, 0))
          DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.keyboard.simulateArranging(finishing: true) }
        } else {
          self.keyboard.simulateArranging()
        }
      }
    case "more", "custom-more": context.toolPanel = .more
    case "commit":
      type("nihao")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.type(" ") }
    case "numbers": context.setKeyboardType(.custom(named: "苹果风格符号1"))
    case "edit": context.toolPanel = .edit
    case "handwriting":
      keyboard.writeSample(finished: true)
    case "handwriting-pinyin": keyboard.showHandwriting(["咲", "笑", "关", "行", "重", "送"], typed: "笑关")
    case "writing": keyboard.writeSample(finished: false)
    case "clipboard":
      var history = ClipboardHistory()
      ["第一条复制的文字", "https://example.com", "Second line"].forEach { history.add($0) }
      context.toolPanel = .clipboard
    case "live", "live-send":
      // 假的翻译，只看流程
      context.translator.translate = { text, _ in
        try await Task.sleep(nanoseconds: 300_000_000)
        return ["你好": "Hello", "你好我们": "Hello, we"][text] ?? "[\(text)]"
      }
      context.translator.start()
      let steps = ["nihao", " ", "women"] + (name == "live-send" ? [" ", "\n"] : [])
      for (index, step) in steps.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 1.2 + 0.5) { [weak self] in
          step == "\n" ? self?.keyboard.textDocumentProxy.insertText(step) : self?.type(step)
        }
      }
    case "voice-listening", "voice-cancel":
      context.toolPanel = .voice
      context.voiceInput.preview(.listening, text: "明天下午三点", willCancel: name == "voice-cancel")
    case "voice-opening":
      context.toolPanel = .voice
      context.voiceInput.preview(.opening)
    case "voice-revising": context.voiceInput.preview(.recognizing, text: "明天下午三点开会")
    case "voice-waiting", "voice-unheard":
      context.toolPanel = .voice
      context.voiceInput.preview(name == "voice-waiting" ? .recognizing : .failed("没听到说话", needsApp: false))
    case "voice":
      context.voiceInput.start(holding: false)
      context.toolPanel = .voice
    case "emoji": // 真的去点工具栏上的按钮
      func find(_ view: UIView) -> UIButton? { (view as? UIButton).flatMap { $0.accessibilityLabel == "表情" ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
      find(keyboard.view)?.sendActions(for: .touchUpInside)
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
