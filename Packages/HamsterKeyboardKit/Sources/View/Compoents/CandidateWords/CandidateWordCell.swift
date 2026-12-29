//
//  CandidateWordCell.swift
//
//
//  Created by morse on 2023/8/19.
//

import UIKit

/**
 候选文字单元格
 */
class CandidateWordCell: UICollectionViewCell {
  public static let identifier = "CandidateWordCell"
  private var candidateSuggestion: CandidateSuggestion? = nil
  private var showIndex: Bool = false
  private var showComment: Bool = false
  private var style: CandidateBarStyle? = nil

  override init(frame: CGRect) {
    super.init(frame: frame)

    contentView.addSubview(candidateLabel)
    NSLayoutConstraint.activate([
      candidateLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
      candidateLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      candidateLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      candidateLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
    ])
  }

  // MARK: 整理

  /// 点了减号
  var onRemove: (() -> Void)?

  private lazy var badge: MinusBadge = {
    let badge = MinusBadge(frame: CGRect(x: 0, y: 0, width: 17, height: 17))
    badge.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .touchUpInside)
    addSubview(badge)
    return badge
  }()

  /// 被拎起来时原位留空
  var isLifted = false {
    didSet {
      guard isLifted != oldValue else { return }
      setNeedsUpdateConfiguration()
      contentView.alpha = isLifted ? 0 : 1
    }
  }

  func setArranging(_ arranging: Bool, removable: Bool, lifted: Bool) {
    isLifted = lifted
    let showsBadge = arranging && removable && !lifted
    if showsBadge || subviews.contains(where: { $0 is MinusBadge }) { badge.isHidden = !showsBadge }
    guard arranging, !lifted, !UIAccessibility.isReduceMotionEnabled else { return layer.removeAnimation(forKey: "jiggle") }
    guard layer.animation(forKey: "jiggle") == nil else { return }
    // 幅度按宽度算，长词转同样的角度会晃得太厉害
    let angle = min(0.045, 1.3 / max(bounds.width, 1))
    let jiggle = CABasicAnimation(keyPath: "transform.rotation.z")
    jiggle.fromValue = -angle
    jiggle.toValue = angle
    jiggle.duration = .random(in: 0.11 ... 0.14)
    jiggle.timeOffset = .random(in: 0 ... 0.2)
    jiggle.autoreverses = true
    jiggle.repeatCount = .infinity
    jiggle.isRemovedOnCompletion = false
    layer.add(jiggle, forKey: "jiggle")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let badge = subviews.first(where: { $0 is MinusBadge }) else { return }
    badge.center = CGPoint(x: bounds.maxX - 9.5, y: 8)
    bringSubviewToFront(badge)
  }

  private var candidateLabel: UILabel = {
    let label = UILabel(frame: .zero)
    label.textAlignment = .center
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
  }()

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  /// 当每次 CandidateSuggestion 发生变化时调用此方法，来更新 UI
  func updateWithCandidateSuggestion(
    _ suggestion: CandidateSuggestion,
    style: CandidateBarStyle? = nil,
    showIndex: Bool? = nil,
    showComment: Bool? = nil
  ) {
    self.style = style
    if let showIndex = showIndex {
      self.showIndex = showIndex
    }
    if let showComment = showComment {
      self.showComment = showComment
    }
    guard candidateSuggestion != suggestion else { return }
    candidateSuggestion = suggestion
    accessibilityLabel = suggestion.text

    // 调用此方法后，下面重载的属性 configurationState 就会包含新的 candidateSuggestion
    setNeedsUpdateConfiguration()
  }

  override func updateConfiguration(using state: UICellConfigurationState) {
    if let style = style, let attributeText = state.candidateSuggestion?.attributeString(showIndex: showIndex, showComment: showComment, style: style) {
      candidateLabel.attributedText = attributeText
    }

    var backgroundConfiguration = UIBackgroundConfiguration.clear()
    if !isLifted, (state.candidateSuggestion?.isAutocomplete ?? false) || state.isSelected || state.isHighlighted {
      backgroundConfiguration.cornerRadius = CGFloat(KeyboardStyle.current.candidateRadius ?? 8)
      backgroundConfiguration.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 3, bottom: 7, trailing: 1)
      backgroundConfiguration.backgroundColor = style?.preferredCandidateBackgroundColor
    }

    self.backgroundConfiguration = backgroundConfiguration
  }

  /// 为 UICellConfigurationState 添加自定义属性 candidateSuggestion
  override var configurationState: UICellConfigurationState {
    var state = super.configurationState
    state.candidateSuggestion = candidateSuggestion
    return state
  }

  override func prepareForReuse() {
    super.prepareForReuse()

    onRemove = nil
    setArranging(false, removable: false, lifted: false)
    candidateSuggestion = nil
    candidateLabel.attributedText = nil
    contentConfiguration = nil
    backgroundConfiguration = nil
  }
}

/// 右上角的小减号，样子照主屏幕：灰色半透明的圆，中间一道短横
private final class MinusBadge: UIButton {
  private let bar = UIView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityLabel = "忘掉这个词"
    let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    glass.frame = bounds
    glass.isUserInteractionEnabled = false
    glass.layer.cornerRadius = bounds.height / 2
    glass.clipsToBounds = true
    glass.contentView.backgroundColor = UIColor.systemGray.withAlphaComponent(0.35)
    bar.frame = CGRect(x: bounds.midX - 4, y: bounds.midY - 0.9, width: 8, height: 1.8)
    bar.layer.cornerRadius = 0.9
    bar.backgroundColor = .label
    glass.contentView.addSubview(bar)
    addSubview(glass)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  /// 圆很小，周围也算点中
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: -7, dy: -7).contains(point)
  }
}

/// 扩展 UIConfigurationStateCustomKey，用来表示 state 中自定义的数据
private extension UIConfigurationStateCustomKey {
  static let candidateSuggestionItem = UIConfigurationStateCustomKey("com.ihsiao.apps.hamster.keyboard.CandidateSuggestionCell.item")
}

/// 扩展 UICellConfigurationState，添加自定义数据属性
private extension UICellConfigurationState {
  var candidateSuggestion: CandidateSuggestion? {
    get {
      self[.candidateSuggestionItem] as? CandidateSuggestion
    }
    set {
      self[.candidateSuggestionItem] = newValue
    }
  }
}

public extension CandidateSuggestion {
  func attributeString(showIndex: Bool, showComment: Bool, style: CandidateBarStyle) -> NSAttributedString {
    let result = NSMutableAttributedString()

    let label = label.trimmingCharacters(in: .whitespaces)
    if showIndex, !label.isEmpty {
      let labelColor = isAutocomplete ? style.preferredCandidateLabelColor : style.candidateLabelColor
      let labelAttributeString = NSAttributedString(string: label, attributes: [.foregroundColor: labelColor, .font: style.candidateLabelFont])
      result.append(labelAttributeString)
    }

    let textColor = isAutocomplete ? style.preferredCandidateTextColor : style.candidateTextColor
    let textAttributeString = NSAttributedString(string: (showIndex && !label.isEmpty) ? " \(title)" : title, attributes: [.foregroundColor: textColor, .font: style.candidateTextFont])
    result.append(textAttributeString)

    if additionalInfo[AppleCalibrator.mark] != nil, let symbol = UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: style.candidateTextFont.pointSize * 0.5)) {
      // 看得出这个是 Apple 智能挑的
      result.append(NSAttributedString(string: " "))
      result.append(NSAttributedString(attachment: NSTextAttachment(image: symbol.withTintColor(style.candidateCommentTextColor))))
    }

    if showComment, let comment = subtitle {
      let commentColor = isAutocomplete ? style.preferredCandidateCommentTextColor : style.candidateCommentTextColor
      let commentAttributeString = NSAttributedString(string: " \(comment)", attributes: [.foregroundColor: commentColor, .font: style.candidateCommentFont])
      result.append(commentAttributeString)
    }

    return result
  }
}
