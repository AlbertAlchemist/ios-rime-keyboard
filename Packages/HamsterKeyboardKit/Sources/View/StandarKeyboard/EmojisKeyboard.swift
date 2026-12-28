//
//  EmojisKeyboard.swift
//
//
//  Created by morse on 2023/9/5.
//

import UIKit

/// Emojis 表情键盘
final class EmojisKeyboard: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
  private let actionHandler: KeyboardActionHandler
  private let keyboardContext: KeyboardContext
  private let sections: [(category: EmojiCategory, emojis: [Emoji])]
  private var tabs = [PanelButton]()

  private lazy var collection: UICollectionView = {
    let layout = UICollectionViewFlowLayout()
    layout.itemSize = CGSize(width: 44, height: 44)
    layout.minimumLineSpacing = 0
    layout.minimumInteritemSpacing = 0
    let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
    view.backgroundColor = .clear
    view.dataSource = self
    view.delegate = self
    view.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
    return view
  }()

  init(actionHandler: KeyboardActionHandler, keyboardContext: KeyboardContext) {
    self.actionHandler = actionHandler
    self.keyboardContext = keyboardContext
    self.sections = EmojiCategory.allCases.map { ($0, $0.emojis) }.filter { !$0.1.isEmpty }
    super.init(frame: .zero)
    overrideUserInterfaceStyle = keyboardContext.colorScheme

    tabs = sections.enumerated().map { index, section in
      PanelButton(section.category.fallbackDisplayEmoji.char, size: 17) { [weak self] in self?.scroll(to: index) }
    }
    let back = PanelButton("返回", size: 15) { actionHandler.handle(.release, on: .returnLastKeyboard) }
    let delete = PanelButton(symbol: "delete.left", size: 15) { keyboardContext.textDocumentProxy.deleteBackward() }
    let bar = UIStackView(.horizontal, spacing: 3, equal: false, [back, UIStackView(.horizontal, spacing: 0, tabs), delete])
    NSLayoutConstraint.activate([
      bar.heightAnchor.constraint(equalToConstant: 38),
      back.widthAnchor.constraint(equalToConstant: 48),
      delete.widthAnchor.constraint(equalToConstant: 48),
    ])
    pin(UIStackView(.vertical, spacing: 4, equal: false, [collection, bar]), inset: 6)
    // 列表自己没有高度，不定死的话整个键盘会缩成一条
    heightConstraint.priority = .defaultHigh
    heightConstraint.isActive = true
    highlight(0)
  }

  /// 和主键盘一样高：四行按键
  private lazy var heightConstraint = heightAnchor.constraint(equalToConstant: rowsHeight)
  private var rowsHeight: CGFloat { KeyboardLayoutConfiguration.standard(for: keyboardContext).rowHeight * 4 }

  override func layoutSubviews() {
    super.layoutSubviews()
    // 横竖屏切换后行高不同
    if heightConstraint.constant != rowsHeight { heightConstraint.constant = rowsHeight }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func scroll(to section: Int) {
    collection.scrollToItem(at: IndexPath(item: 0, section: section), at: .top, animated: false)
    highlight(section)
  }

  private func highlight(_ section: Int) {
    tabs.enumerated().forEach { $1.isOn = $0 == section }
  }

  func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

  func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].emojis.count }

  func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
    let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath)
    (cell as? EmojiCell)?.label.text = sections[indexPath.section].emojis[indexPath.item].char
    return cell
  }

  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    let emoji = sections[indexPath.section].emojis[indexPath.item]
    keyboardContext.textDocumentProxy.insertText(emoji.char)
    EmojiCategory.frequentEmojiProvider.registerEmoji(emoji)
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView.isDragging || scrollView.isDecelerating,
          let first = collection.indexPathsForVisibleItems.min() else { return }
    highlight(first.section)
  }
}

private final class EmojiCell: UICollectionViewCell {
  let label = UILabel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    label.font = .systemFont(ofSize: 30)
    label.textAlignment = .center
    contentView.pin(label)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}
