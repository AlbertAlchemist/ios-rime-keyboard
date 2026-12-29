//
//  Handwriting.swift
//
//  直接在按键上手写：手指划得够长就当成写字，停笔后自动识别、上屏。
//  识别只用系统自带的（iOS 27）。
//

import Combine
import HamsterKit
import PencilKit
import UIKit

/// 一笔里的一个点
struct InkPoint: Equatable {
  var location: CGPoint
  var time: TimeInterval
}

enum SystemHandwriting {
  struct Reading {
    var best: String?
    var others: String?
  }

  static var isSupported: Bool {
    #if compiler(>=6.4)
    if #available(iOS 27.0, *) { return true }
    #endif
    return false
  }

  #if compiler(>=6.4)
  @MainActor private static var loaded: Any?

  /// 载入一次要几秒，留着反复用
  @available(iOS 27.0, *)
  @MainActor private static func shared() -> PKStrokeRecognizer {
    if let recognizer = loaded as? PKStrokeRecognizer { return recognizer }
    let recognizer = PKStrokeRecognizer(preferredLanguages: ["zh-Hans", "en"].map { Locale.Language(identifier: $0) })
    loaded = recognizer
    return recognizer
  }
  #endif

  static func read(_ strokes: [[InkPoint]]) async throws -> Reading {
    #if compiler(>=6.4)
    if #available(iOS 27.0, *) {
      let recognizer = await shared()
      await recognizer.updateDrawing(drawing(strokes))
      return Reading(best: await recognizer.recognizedText(), others: await recognizer.indexableContent)
    }
    #endif
    throw CocoaError(.featureUnsupported)
  }

  static func drawing(_ strokes: [[InkPoint]]) -> PKDrawing {
    let begin = Date().addingTimeInterval(-(strokes.last?.last?.time ?? 0) + (strokes.first?.first?.time ?? 0))
    let origin = strokes.first?.first?.time ?? 0
    return PKDrawing(strokes: strokes.filter { !$0.isEmpty }.map { points in
      let start = points[0].time
      let controls = points.map {
        PKStrokePoint(location: $0.location, timeOffset: $0.time - start, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
      }
      return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: controls, creationDate: begin.addingTimeInterval(start - origin)))
    })
  }

  /// 首选在前，其余去重；去掉空白
  static func candidates(_ reading: Reading) -> [String] {
    let others = (reading.others ?? "").components(separatedBy: .whitespacesAndNewlines)
    return ([reading.best ?? ""] + others)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .reduce(into: []) { if !$1.isEmpty, !$0.contains($1), $0.count < 12 { $0.append($1) } }
  }
}

/// 打字和手写怎么分
enum InkRule {
  static func length(_ points: [InkPoint]) -> CGFloat {
    zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.location.x - $1.0.location.x, $1.1.location.y - $1.0.location.y) }
  }

  /// isSwipe：正好是这个键设了功能的划动方向；isUp：往上
  static func isWriting(_ points: [InkPoint], isSwipe: Bool, isUp: Bool) -> Bool {
    guard let first = points.first, let last = points.last else { return false }
    let length = length(points), time = last.time - first.time
    // 打得快时手指也会滑，但又短又快
    guard length >= 45, time >= 0.1 || (length >= 90 && time >= 0.06) else { return false }
    guard isSwipe else { return true }
    // 直直地划，让给按键的划动；汉字没有直着往上的起笔
    let direct = hypot(last.location.x - first.location.x, last.location.y - first.location.y)
    if direct < length * 0.85 { return true }
    return !isUp && (length >= 100 || time > 0.35)
  }
}

/// 一次手写：从第一笔到停笔
@MainActor
public final class Handwriting: ObservableObject {
  struct Bar: Equatable {
    var candidates: [String]
    /// 没打过的字标上读音，最常用的在前
    var readings: [String: [String]] = [:]
    var note: String
  }

  /// 候选栏位置显示的内容，nil 表示不显示
  @Published private(set) var bar: Bar?
  private(set) var isWriting = false

  var proxy: () -> UITextDocumentProxy? = { nil }
  var composition: () -> String = { "" }
  var clearComposition: () -> Void = {}
  /// 这个字定下来了
  var learn: (String) -> Void = { _ in }
  /// 这几个字用拼音打过
  var isTyped: (String) -> Bool = { _ in true }
  var onInk: ([[InkPoint]]) -> Void = { _ in }
  var isEnabled: () -> Bool = { AssistantSettings.writesOnKeys && SystemHandwriting.isSupported }
  var read: ([[InkPoint]]) async throws -> SystemHandwriting.Reading = SystemHandwriting.read
  /// 停笔多久算写完
  var pause: TimeInterval = 0.6

  private var strokes: [[InkPoint]] = [] { didSet { onInk(strokes) } }
  /// 前一下很短的点按，可能是「丶」
  private var dot: [InkPoint]?
  private var inserted = ""
  private var isWarm = false
  private var timer: Task<Void, Never>?
  private var reading: Task<Void, Never>?

  nonisolated init() {}

  // MARK: 判断

  /// 没有正在打的拼音，也不是连着打字，这一下才可能是写字
  func mayStart(at time: TimeInterval, lastPress: TimeInterval) -> Bool {
    guard isEnabled() else { return false }
    let typed = composition()
    if typed.isEmpty { return time - lastPress > 0.25 }
    // 先点了一点、打出一个字母，紧接着是长笔画：那一点是起笔
    guard typed.count == 1, let end = dot?.last?.time else { return false }
    return time - end < 0.8
  }

  /// 只有带一点拖动的才可能是「丶」
  func noteTap(_ points: [InkPoint]) {
    dot = composition().isEmpty && InkRule.length(points) >= 8 ? points : nil
  }

  // MARK: 写

  func start(_ points: [InkPoint]) {
    settle()
    var first = [points]
    if let dot = dot, composition().count == 1 { first.insert(dot, at: 0) }
    dot = nil
    // 收掉那一点打出的字母，或者还显示着的联想词
    clearComposition()
    isWriting = true
    if !isWarm {
      // 边写边载入识别数据，停笔时就不用等
      isWarm = true
      Task { [read] in _ = try? await read([points]) }
    }
    strokes = first
    bar = Bar(candidates: [], note: "手写")
  }

  func beginStroke(_ points: [InkPoint]) {
    timer?.cancel()
    strokes.append(points)
  }

  func extendStroke(_ points: [InkPoint]) {
    guard !strokes.isEmpty else { return }
    strokes[strokes.count - 1] += points
  }

  func endStroke() {
    timer?.cancel()
    timer = Task { [weak self, pause] in
      try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
      guard !Task.isCancelled else { return }
      self?.finish()
    }
  }

  var lastStrokeIsDot: Bool { InkRule.length(strokes.last ?? []) < 10 }

  func dropLastStroke() { _ = strokes.popLast() }

  func discard() {
    timer?.cancel()
    isWriting = false
    strokes = []
    bar = nil
  }

  /// 写完了，识别并上屏。前一个字还没认完就排在它后面
  func finish(then action: @escaping () -> Void = {}) {
    timer?.cancel()
    let written = strokes, previous = reading
    isWriting = false
    strokes = []
    reading = Task { [weak self] in
      await previous?.value
      await self?.recognize(written)
      action()
    }
  }

  private func recognize(_ written: [[InkPoint]]) async {
    let start = Date()
    var note = "没有认出来"
    // 第一次要载入识别数据，没有结果时多试两次
    for attempt in 0 ..< 3 {
      if attempt > 0 { try? await Task.sleep(nanoseconds: 300_000_000) }
      do {
        let found = SystemHandwriting.candidates(try await read(written))
        guard let best = found.first else { continue }
        proxy()?.insertText(best)
        if !inserted.isEmpty { learn(inserted) }
        inserted = best
        let readings = Dictionary(uniqueKeysWithValues: found.filter { !isTyped($0) }.map { ($0, Readings.of($0)) })
        if !isWriting { bar = Bar(candidates: found, readings: readings, note: "\(Int(Date().timeIntervalSince(start) * 1000)) 毫秒") }
        return
      } catch { note = "识别出错：\((error as NSError).code)" }
    }
    inserted = ""
    if !isWriting { bar = Bar(candidates: [], note: "\(note)（苹果识别）· 震动：\(AppleKeyHaptics.shared.status)") }
  }

  // MARK: 结果

  /// 换成另一个候选
  func choose(_ text: String) {
    guard let proxy = proxy() else { return }
    // 光标已经移走时不能删，直接收起
    if text != inserted, !inserted.isEmpty, proxy.documentContextBeforeInput?.hasSuffix(inserted) == true {
      inserted.forEach { _ in proxy.deleteBackward() }
      proxy.insertText(text)
      inserted = text
    }
    settle()
  }

  /// 上一个字就这样定了。接着就按删除的，多半是认错了，不记
  func settle(isDeleting: Bool = false) {
    if !inserted.isEmpty, !isDeleting { learn(inserted) }
    inserted = ""
    if bar != nil { bar = nil }
  }

  func close() {
    discard()
    settle()
    dot = nil
  }
}

/// 笔迹，盖在按键上
final class InkLayer: CAShapeLayer {
  private let ink = CAShapeLayer()

  override init() {
    super.init()
    zPosition = 100
    ink.fillColor = nil
    ink.lineWidth = 6
    ink.lineCap = .round
    ink.lineJoin = .round
    addSublayer(ink)
  }

  override init(layer: Any) { super.init(layer: layer) }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show(_ strokes: [[InkPoint]], in bounds: CGRect, traits: UITraitCollection) {
    let path = UIBezierPath()
    for points in strokes {
      guard let first = points.first else { continue }
      path.move(to: first.location)
      points.dropFirst().forEach { path.addLine(to: $0.location) }
      if points.count == 1 { path.addLine(to: CGPoint(x: first.location.x + 0.1, y: first.location.y)) }
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    isHidden = strokes.isEmpty
    // 按键淡下去，看得清笔迹
    self.path = UIBezierPath(rect: bounds).cgPath
    fillColor = UIColor.keyboardPlate(dark: traits.userInterfaceStyle == .dark).withAlphaComponent(0.7).cgColor
    ink.strokeColor = UIColor.label.resolvedColor(with: traits).cgColor
    ink.path = path.cgPath
    CATransaction.commit()
  }
}

/// 候选栏位置的一排识别结果
final class HandwritingBar: UIView {
  private let handwriting: Handwriting
  private let row = UIStackView(.horizontal, spacing: 4, equal: false, [])
  private let note = UILabel()

  init(handwriting: Handwriting) {
    self.handwriting = handwriting
    super.init(frame: .zero)
    layer.cornerRadius = 8.5
    note.font = .systemFont(ofSize: 12)
    note.textColor = .secondaryLabel
    note.setContentHuggingPriority(.required, for: .horizontal)
    note.setContentCompressionResistancePriority(.required, for: .horizontal)
    let scroll = UIScrollView()
    scroll.showsHorizontalScrollIndicator = false
    scroll.hideEdgeEffects()
    scroll.pin(row)
    row.heightAnchor.constraint(equalTo: scroll.heightAnchor).isActive = true
    pin(UIStackView(.horizontal, spacing: 6, equal: false, [scroll, note]), inset: 6)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show(_ content: Handwriting.Bar?) {
    isHidden = content == nil
    row.arrangedSubviews.forEach { $0.removeFromSuperview() }
    note.text = content?.note
    for text in content?.candidates ?? [] {
      let button = PanelButton(text, size: 20) { [weak self] in self?.handwriting.choose(text) }
      if let readings = content?.readings[text], !readings.isEmpty {
        let title = NSMutableAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 20), .foregroundColor: UIColor.label])
        for (index, reading) in readings.enumerated() {
          // 最常用的读音深一些
          title.append(NSAttributedString(string: " " + reading, attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: index == 0 ? .medium : .regular),
            .foregroundColor: index == 0 ? UIColor.label : UIColor.secondaryLabel,
          ]))
        }
        button.setAttributedTitle(title, for: .normal)
        button.titleLabel?.adjustsFontSizeToFitWidth = false
        button.accessibilityLabel = title.string
      }
      button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
      button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
      row.addArrangedSubview(button)
    }
  }
}

#if DEBUG
public extension KeyboardInputViewController {
  /// 截图用：假装认出了这些字
  func showHandwriting(_ found: [String], typed: String) {
    let handwriting = keyboardContext.handwriting
    handwriting.read = { _ in .init(best: found.first, others: found.joined(separator: " ")) }
    handwriting.isTyped = { typed.contains($0) }
    writeSample(finished: true)
  }

  /// 截图用：模拟器的识别只认拉丁字母，写一个 LT
  func writeSample(finished: Bool) {
    let lines: [[CGPoint]] = [
      [.init(x: 40, y: 20), .init(x: 40, y: 110), .init(x: 95, y: 110)],
      [.init(x: 120, y: 20), .init(x: 190, y: 20)],
      [.init(x: 155, y: 20), .init(x: 155, y: 110)],
    ]
    var time = 0.0
    let sample = lines.map { corners -> [InkPoint] in
      time += 0.2
      return zip(corners, corners.dropFirst()).flatMap { from, to in
        (0 ... 12).map { step -> InkPoint in
          time += 0.01
          let part = CGFloat(step) / 12
          return InkPoint(location: CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), time: time)
        }
      }
    }
    func find(_ view: UIView) -> KeyboardTouchView? { view as? KeyboardTouchView ?? view.subviews.lazy.compactMap(find).first }
    find(view)?.write(sample, finished: finished)
  }
}
#endif
