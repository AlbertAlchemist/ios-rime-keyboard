import UIKit

/// 整理候选词，手感照主屏幕整理 App：长按开始抖动，拖动换位置，右上角减号忘掉这个词。
///
/// 长按以后手指不用松开就能接着拖。点一下空白处就算整理好；展开后词排满了没有空白，点在词上也一样，不会上屏。
@MainActor
final class CandidateArranger: NSObject, UIGestureRecognizerDelegate {
  private unowned let view: CandidateWordsCollectionView

  /// 整理中的顺序，没在整理时为 nil
  private(set) var items: [CandidateSuggestion]?
  var isActive: Bool { items != nil }
  /// 开始、结束时通知候选栏换图标
  var onChange: ((Bool) -> Void)?

  /// 已经忘掉的不再显示减号，看得出点过了
  private var forgotten: Set<String> = []

  /// 正拎着的词
  private var lifted: (id: UUID, picture: UIView, grip: CGPoint, start: Int)?
  private var began = Date.distantPast
  private var finger = CGPoint.zero
  /// 按下的地方。铺满时词会重新排，手指真的动了才开始换位置
  private var origin: CGPoint?
  private var scroller: CADisplayLink?

  private lazy var press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress))
  private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(finish))
  private static let firstPress = 0.5, nextPress = 0.12

  init(view: CandidateWordsCollectionView) {
    self.view = view
  }

  func install() {
    press.minimumPressDuration = Self.firstPress
    press.delegate = self
    tap.isEnabled = false
    tap.delegate = self
    view.addGestureRecognizer(press)
    view.addGestureRecognizer(tap)
  }

  // MARK: 开始和结束

  func start() {
    guard !isActive, !view.rimeContext.suggestions.isEmpty else { return }
    items = view.rimeContext.suggestions
    forgotten = []
    began = Date()
    // 已经在抖了，再拖不用等那么久
    press.minimumPressDuration = Self.nextPress
    tap.isEnabled = true
    feel(.start)
    decorateVisible()
    onChange?(true)
  }

  /// 整理好了，照新顺序显示
  @objc func finish() {
    guard let items = items else { return }
    cancel()
    view.rimeContext.suggestions = RimeContext.renumbered(items, highlightsFirst: view.rimeContext.suggestions.first?.isAutocomplete ?? false)
  }

  /// 在 App 里点了别处。刚打的字的通知会晚到，不算；正拖着也不算
  func hostTouched() {
    guard lifted == nil, Date().timeIntervalSince(began) > 0.3 else { return }
    finish()
  }

  /// 候选词已经换了，直接收起
  func cancel() {
    guard isActive else { return }
    putDown(animated: false)
    items = nil
    press.minimumPressDuration = Self.firstPress
    tap.isEnabled = false
    decorateVisible()
    onChange?(false)
  }

  func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    !(touch.view is UIControl)
  }

  // MARK: 样子

  func decorate(_ cell: CandidateWordCell, with item: CandidateSuggestion) {
    cell.setArranging(isActive, removable: !item.isCorrection && !forgotten.contains(item.text), lifted: lifted?.id == item.id)
    cell.onRemove = { [weak self] in self?.remove(item) }
  }

  private func decorateVisible() {
    for path in view.indexPathsForVisibleItems where path.item < view.items.count {
      if let cell = view.cellForItem(at: path) as? CandidateWordCell { decorate(cell, with: view.items[path.item]) }
    }
  }

  // MARK: 减号

  func remove(_ item: CandidateSuggestion) {
    guard let items = items, lifted == nil else { return }
    feel(.remove)
    forgotten.insert(item.text)
    self.items = view.rimeContext.forget(item, in: items)
    UIView.transition(with: view, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
      self.view.reloadData()
      self.view.layoutIfNeeded()
    }
  }

  // MARK: 拖动

  @objc private func handlePress() {
    track(press.state, at: press.location(in: view))
  }

  func track(_ state: UIGestureRecognizer.State, at point: CGPoint) {
    finger = point
    switch state {
    case .began:
      guard let path = view.indexPathForItem(at: finger) else { return }
      start()
      origin = finger
      pickUp(path)
    case .changed:
      if let origin = origin {
        guard hypot(finger.x - origin.x, finger.y - origin.y) > 8 else { return }
        self.origin = nil
      }
      follow()
    case .ended, .cancelled, .failed: putDown(animated: true)
    default: break
    }
  }

  /// 英文的第一个是原样输入，不能动，也不能挤到它前面
  private var firstPlace: Int { view.rimeContext.asciiMode && !view.rimeContext.userInputKey.isEmpty ? 1 : 0 }

  private func pickUp(_ path: IndexPath) {
    guard let items = items, lifted == nil, path.item < items.count, path.item >= firstPlace, !items[path.item].isCorrection,
          let cell = view.cellForItem(at: path) as? CandidateWordCell,
          let picture = cell.snapshotView(afterScreenUpdates: false) else { return }
    picture.center = cell.center
    picture.layer.zPosition = 100
    picture.isUserInteractionEnabled = false
    view.addSubview(picture)
    lifted = (items[path.item].id, picture, CGPoint(x: cell.center.x - finger.x, y: cell.center.y - finger.y), path.item)
    decorate(cell, with: items[path.item])
    UIView.animate(withDuration: 0.18) {
      picture.transform = CGAffineTransform(scaleX: 1.15, y: 1.15)
      picture.alpha = 0.9
    }
    // 拖到边上时自动滚动
    let scroller = CADisplayLink(target: self, selector: #selector(scrollAtEdge))
    scroller.add(to: .main, forMode: .common)
    self.scroller = scroller
  }

  private func follow() {
    guard let lifted = lifted else { return }
    let center = CGPoint(x: finger.x + lifted.grip.x, y: view.candidatesViewState.isCollapse() ? lifted.picture.center.y : finger.y + lifted.grip.y)
    lifted.picture.center = center
    guard let from = items?.firstIndex(where: { $0.id == lifted.id }), let to = place(for: center, from: from), to != from else { return }
    move(from, to)
  }

  /// 过了对方的中线才换，不然宽窄不同的词会来回跳
  private func place(for center: CGPoint, from: Int) -> Int? {
    guard let target = view.indexPathForItem(at: center), target.item != from,
          let frame = view.layoutAttributesForItem(at: target)?.frame,
          let own = view.layoutAttributesForItem(at: IndexPath(item: from, section: 0))?.frame else { return nil }
    if abs(frame.midY - own.midY) < 4 {
      guard target.item > from ? center.x > frame.midX : center.x < frame.midX else { return nil }
    }
    return max(target.item, firstPlace)
  }

  func move(_ from: Int, _ to: Int) {
    guard var items = items else { return }
    items.insert(items.remove(at: from), at: to)
    feel(.cross)
    view.performBatchUpdates {
      self.items = items
      self.view.moveItem(at: IndexPath(item: from, section: 0), to: IndexPath(item: to, section: 0))
    } completion: { [weak self] _ in
      // 动画没放完时系统会忽略刷新，这时已经整理好或又打字了的话，要补一次
      if let self = self, !self.isActive { self.view.reloadData() }
    }
  }

  @objc private func scrollAtEdge() {
    guard lifted != nil, origin == nil else { return }
    let isRow = view.candidatesViewState.isCollapse()
    let seen = view.bounds, edge: CGFloat = 26, step: CGFloat = 5
    let now = isRow ? finger.x - seen.minX : finger.y - seen.minY
    let length = isRow ? seen.width : seen.height
    let change = now < edge ? -step : now > length - edge ? step : 0
    guard change != 0 else { return }
    let old = isRow ? view.contentOffset.x : view.contentOffset.y
    let limit = max(0, (isRow ? view.contentSize.width : view.contentSize.height) - length)
    let new = min(max(old + change, 0), limit)
    guard new != old else { return }
    view.contentOffset = isRow ? CGPoint(x: new, y: view.contentOffset.y) : CGPoint(x: view.contentOffset.x, y: new)
    finger = press.location(in: view)
    follow()
  }

  private func putDown(animated: Bool) {
    guard let lifted = lifted else { return }
    scroller?.invalidate()
    scroller = nil
    let end = items?.firstIndex { $0.id == lifted.id }
    if animated { feel(.drop) }
    if animated, let end = end, end != lifted.start, let items = items { view.rimeContext.pin(items[end], in: items) }

    let settle = { [weak self] in
      lifted.picture.removeFromSuperview()
      // 飞回去的途中可能又拎起了别的词
      if self?.lifted?.id == lifted.id { self?.lifted = nil }
      self?.decorateVisible()
    }
    guard animated, let end = end, let frame = view.layoutAttributesForItem(at: IndexPath(item: end, section: 0))?.frame else { return settle() }
    UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseOut) {
      lifted.picture.transform = .identity
      lifted.picture.alpha = 1
      lifted.picture.center = CGPoint(x: frame.midX, y: frame.midY)
    } completion: { _ in settle() }
  }

  // MARK: 震动

  enum Feeling { case start, cross, drop, remove }
  /// 测试用
  var onFeel: ((Feeling) -> Void)?

  /// 开始时重一点，越过一个词轻轻一格，放下是软的，减号是脆的。跟随键盘的震动开关
  private func feel(_ feeling: Feeling) {
    onFeel?(feeling)
    guard view.keyboardContext.hamsterConfiguration?.keyboard?.enableHapticFeedback ?? false else { return }
    switch feeling {
    case .start:
      heavy.impactOccurred()
      [soft, rigid].forEach { $0.prepare() }
      tick.prepare()
    case .cross:
      tick.selectionChanged()
      tick.prepare()
    case .drop: soft.impactOccurred()
    case .remove: rigid.impactOccurred()
    }
  }

  private let heavy = UIImpactFeedbackGenerator(style: .medium)
  private let soft = UIImpactFeedbackGenerator(style: .soft)
  private let rigid = UIImpactFeedbackGenerator(style: .rigid)
  private let tick = UISelectionFeedbackGenerator()
}
