//
//  NumberNineGridSymbolListTableView.swift
//  Hamster
//
//  Created by morse on 2023/6/16.
//

import Combine
import HamsterUIKit
import ProgressHUD
import UIKit

/// 符号编辑View
public class SymbolEditorView: NibLessView {
  /// 列表里的一行。用 id 找行，移动、删除之后也不会改错
  private struct Row {
    let id = UUID()
    var text: String
  }

  // MARK: properties

  private var subscriptions = Set<AnyCancellable>()

  private let headerTitle: String
  private let getSymbols: () -> [String]
  private var rows: [Row]

  private let symbolsDidSet: ([String]) -> Void
  private var symbolTableIsEditingPublished: AnyPublisher<Bool, Never>
  private var reloadDataPublished: AnyPublisher<Bool, Never>

  lazy var tableView: UITableView = {
    let tableView = UITableView(frame: .zero, style: .insetGrouped)
    tableView.register(TextFieldTableViewCell.self, forCellReuseIdentifier: TextFieldTableViewCell.identifier)
    tableView.register(ButtonTableViewCell.self, forCellReuseIdentifier: ButtonTableViewCell.identifier)
    tableView.allowsSelection = false
    tableView.delegate = self
    tableView.dataSource = self
    return tableView
  }()

  // 重置符号按钮
  private var needRestButton: Bool
  private var restButtonAction: (() throws -> Void)?

  private lazy var addItem = SettingItemModel(
    text: "添加符号",
    type: .button,
    buttonAction: { [weak self] in await self?.addTableRow() }
  )

  private lazy var restItem = SettingItemModel(
    text: "恢复默认",
    textTintColor: .systemRed,
    type: .button,
    buttonAction: { [weak self] in await self?.restSymbols() }
  )

  // MARK: methods

  /**
   * 符号列表编辑组件
   */
  init(
    frame: CGRect = .zero,
    headerTitle: String = "",
    getSymbols: @escaping () -> [String],
    symbolsDidSet: @escaping ([String]) -> Void,
    symbolTableIsEditingPublished: AnyPublisher<Bool, Never>,
    reloadDataPublished: AnyPublisher<Bool, Never>,
    needRestButton: Bool = false,
    restButtonAction: (() throws -> Void)? = nil
  ) {
    self.headerTitle = headerTitle
    self.getSymbols = getSymbols
    self.rows = getSymbols().map { Row(text: $0) }
    self.symbolsDidSet = symbolsDidSet
    self.symbolTableIsEditingPublished = symbolTableIsEditingPublished
    self.reloadDataPublished = reloadDataPublished
    self.needRestButton = needRestButton
    self.restButtonAction = restButtonAction

    super.init(frame: frame)

    setupView()

    self.symbolTableIsEditingPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] in
        tableView.setEditing($0, animated: true)
        if tableView.isEditing {
          tableView.endEditing(true)
        }
      }
      .store(in: &subscriptions)

    self.reloadDataPublished
      .receive(on: DispatchQueue.main)
      .sink { [unowned self] _ in
        reloadSymbols()
      }
      .store(in: &subscriptions)
  }

  func setupView() {
    backgroundColor = .systemGroupedBackground
    addSubview(tableView)
    tableView.fillSuperview()
  }

  override public func didMoveToWindow() {
    super.didMoveToWindow()

    if let _ = window {
      reloadSymbols()
    }
  }

  override public func layoutSubviews() {
    super.layoutSubviews()

    // 键盘弹出时列表会变矮，让刚添加的空行仍然看得见
    if let last = rows.last, last.text.isEmpty {
      tableView.scrollToRow(at: IndexPath(row: rows.count - 1, section: 0), at: .none, animated: false)
    }
  }
}

// MARK: custom methods

extension SymbolEditorView {
  private func reloadSymbols() {
    rows = getSymbols().map { Row(text: $0) }
    tableView.reloadData()
  }

  /// 刚添加还没填的空行不保存
  private func save() {
    symbolsDidSet(rows.map(\.text).filter { !$0.isEmpty })
  }

  /// 某一行输入完了：清空就是删掉
  private func commit(_ text: String, id: UUID) {
    guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
    if text.isEmpty {
      rows.remove(at: index)
      tableView.reloadData()
    } else {
      rows[index].text = text
    }
    save()
  }

  private func addTableRow() {
    // 先收下正在输入的那一行
    tableView.endEditing(true)

    // 注意：先更新数据源, 在添加行
    rows.append(Row(text: ""))
    tableView.reloadData()
    tableView.layoutIfNeeded()

    let indexPath = IndexPath(row: rows.count - 1, section: 0)
    tableView.scrollToRow(at: indexPath, at: .middle, animated: false)
    tableView.layoutIfNeeded()
    (tableView.cellForRow(at: indexPath) as? TextFieldTableViewCell)?.textField.becomeFirstResponder()
  }

  private func restSymbols() {
    confirm("恢复默认？", message: "你的修改会丢失。", action: "恢复") { [weak self] in
      do {
        try self?.restButtonAction?()
      } catch {
        ProgressHUD.failed("恢复失败", interaction: false, delay: 1.5)
      }
    }
  }
}

extension SymbolEditorView: UITableViewDataSource {
  /// 符号、添加、恢复默认
  public func numberOfSections(in tableView: UITableView) -> Int {
    needRestButton ? 3 : 2
  }

  public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? rows.count : 1
  }

  public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    if indexPath.section > 0 {
      let cell = tableView.dequeueReusableCell(withIdentifier: ButtonTableViewCell.identifier, for: indexPath)
      guard let cell = cell as? ButtonTableViewCell else { return cell }
      cell.updateWithSettingItem(indexPath.section == 1 ? addItem : restItem)
      return cell
    }

    let cell = tableView.dequeueReusableCell(withIdentifier: TextFieldTableViewCell.identifier, for: indexPath)
    guard let cell = cell as? TextFieldTableViewCell else { return cell }
    let id = rows[indexPath.row].id
    cell.updateWithSettingItem(SettingItemModel(
      textValue: { [weak self] in self?.rows.first(where: { $0.id == id })?.text ?? "" },
      textHandled: { [weak self] in self?.commit($0, id: id) }
    ))
    return cell
  }

  public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    section == 0 && !headerTitle.isEmpty ? headerTitle : nil
  }
}

extension SymbolEditorView: UITableViewDelegate {
  public func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
    indexPath.section == 0
  }

  public func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
    // 只在符号这一组里移动
    proposedDestinationIndexPath.section == 0 ? proposedDestinationIndexPath : IndexPath(row: rows.count - 1, section: 0)
  }

  public func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
    let row = rows.remove(at: sourceIndexPath.row)
    rows.insert(row, at: destinationIndexPath.row)
    save()
  }

  public func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
    indexPath.section == 0
  }

  public func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
    if editingStyle == .delete {
      rows.remove(at: indexPath.row)
      save()
      tableView.deleteRows(at: [indexPath], with: .automatic)
    }
  }
}
