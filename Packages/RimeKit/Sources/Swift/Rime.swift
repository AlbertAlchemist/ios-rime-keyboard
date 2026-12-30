//
//  Rime.swift
//  Hamster
//
//  Created by morse on 14/5/2023.
//

import Foundation
import HamsterKit
import os
@_exported import RimeKitObjC

/// 对 librime 的二次封装
public class Rime {
  private let logger = Logger(
    subsystem: "com.ihsiao.apps.hamster.RimeKit",
    category: "Rime"
  )

  public static let shared: Rime = .init()

  typealias DeployCallbackFunction = () -> Void
  typealias ChangeCallbackFunction = (String) -> Void

  private var isFirstRun = true

  private var traits: IRimeTraits?
  /// 正在用的用户目录
  public var userDataFolder: URL? { traits?.userDataDir.map { URL(fileURLWithPath: $0, isDirectory: true) } }

  /// rime session
  private var session: RimeSessionId = 0
  private var currentInputSchema: String = ""
  private var currentSimplifiedModeKey: String = ""
  private var currentSimplifiedModeValue: Bool = false
  private let rimeAPI = IRimeAPI()

  private var deployStartCallback: DeployCallbackFunction?
  private var deploySuccessCallback: DeployCallbackFunction?
  private var deployFailureCallback: DeployCallbackFunction?
  private var changeModeCallback: ChangeCallbackFunction?
  private var loadingSchemaCallback: ChangeCallbackFunction?

  private init() {}

  /// 引擎不能同时从两个线程用：键盘在后台启动它时，主线程可能已经在打字了
  private let lock = NSRecursiveLock()

  /// 独占引擎做完一组操作，期间别的线程等着
  public func exclusively<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }

  public func API() -> IRimeAPI {
    return rimeAPI
  }

  public static func createTraits(sharedSupportDir: String, userDataDir: String, models: [String] = []) -> IRimeTraits {
    let traits = IRimeTraits()
    traits.sharedDataDir = sharedSupportDir
    traits.userDataDir = userDataDir
    traits.distributionCodeName = "Hamster"
    traits.distributionName = "Hamster"
    traits.distributionVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    // appName设置名字后, 在重复调用rimeAPI.setup()方法时会产生异常
    // utilities.cc:365] Check failed: !IsGoogleLoggingInitialized() You called InitGoogleLogging() twice!
    // 所以需要判断是否首次运行
    traits.appName = "rime.Hamster"
    // 不写日志文件。日志库会一直锁着它，关了引擎也不放，键盘带着锁被挂起就会被系统结束（0xDEAD10CC）
    traits.logDir = ""
    traits.minLogLevel = 2
    if !models.isEmpty {
      traits.modules = models
//    traits.modules = ["core", "dict", "gears", "levers", "lua"]
//    traits.modules = ["core", "dict", "gears", "lua"]
    }
    return traits
  }

  /// 告诉系统：带着词库的锁被挂起没关系，不必因此结束键盘（0xDEAD10CC）。
  ///
  /// 正在打字的 App 被划掉时，键盘几十毫秒内就被挂起，来不及关词库。这个标记和 WebKit 用的一样。
  /// 只能按路径加：在本进程里打开再关上 LOCK，会把词库自己的锁弄丢。
  private func markLocks() {
    guard let folder = traits?.userDataDir,
          let items = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
    var results: [String] = []
    for item in items where item.hasSuffix(".userdb") {
      var value: UInt8 = 0xFF
      let failed = setxattr("\(folder)/\(item)/LOCK", Self.suspendAttribute, &value, 1, 0, 0) != 0
      results.append(failed ? "\(item) 错误 \(errno)" : "\(item) 成功")
    }
    lockMarks = results.joined(separator: "，")
  }

  /// 上一次加标记的结果，查问题用
  public private(set) var lockMarks = ""

  static let suspendAttribute = "com.apple.runningboard.can-suspend-locked"

  public func setNotificationDelegate(_ delegate: IRimeNotificationDelegate) {
    rimeAPI.setNotificationDelegate(delegate)
  }

  public func setupRime(sharedSupportDir: String, userDataDir: String) {
    setupRime(Self.createTraits(sharedSupportDir: sharedSupportDir, userDataDir: userDataDir))
  }

  public func setupRime(_ traits: IRimeTraits) {
    if isFirstRun {
      rimeAPI.setup(traits)
      isFirstRun = false
    }
  }

  public func initialize(_ traits: IRimeTraits? = nil) {
    rimeAPI.initialize(traits)
  }

  public func start(_ traits: IRimeTraits? = nil, maintenance: Bool = false, fullCheck: Bool = false) {
    lock.lock()
    defer { lock.unlock() }
    if let traits = traits {
      setupRime(traits)
    }

    self.traits = traits

    initialize(traits)

    if maintenance {
      rimeAPI.startMaintenance(fullCheck)
    }

    // session = rimeAPI.createSession()
  }

  public func deploy(_ traits: IRimeTraits? = nil) -> Bool {
    rimeAPI.deployerInitialize(traits)
    return rimeAPI.deploy()
  }

  public func isRunning() -> Bool {
    return session != 0
  }

  public func shutdown() {
    lock.lock()
    defer { lock.unlock() }
    rimeAPI.destroySession(session)
    session = 0
    rimeAPI.finalize()
  }

  public func getSession() -> RimeSessionId {
    return session
  }

  public func createSession() {
    lock.lock()
    defer { lock.unlock() }
    if !isRunning() {
      markLocks()
      session = rimeAPI.createSession()
      // 词库可能是刚建出来的
      markLocks()
    }
  }

  public func restSession() {
    lock.lock()
    defer { lock.unlock() }
    rimeAPI.destroySession(session)
    session = rimeAPI.createSession()
  }

  public func openSchema(schema: String) -> IRimeConfig {
    rimeAPI.openSchema(schema)
  }

  public func simplifiedChineseMode(key: String) -> Bool {
    // 键盘刚弹出、引擎还在启动时不等它，免得卡住界面
    guard lock.try() else { return false }
    defer { lock.unlock() }
    return rimeAPI.getOption(session, andOption: key)
  }

  public func setSimplifiedChineseMode(key: String, value: Bool) {
    lock.lock()
    defer { lock.unlock() }
    currentSimplifiedModeKey = key
    currentSimplifiedModeValue = value
    rimeAPI.setOption(session, andOption: key, andValue: value)
  }

  public func inputKey(_ key: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    createSession()
    return rimeAPI.processKey(key, andSession: session)
  }

  public func inputKeyCode(_ keycode: Int32, modifier: Int32 = 0) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    createSession()
    return rimeAPI.processKeyCode(keycode, modifier: modifier, andSession: session)
  }

  public func replaceInputKeys(_ inputKeys: String, startPos: Int, count: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.replaceInputKeys(inputKeys, withStartPos: Int32(startPos), andCount: Int32(count), andSession: session)
  }

  public func candidateList() -> [CandidateWord] {
    lock.lock()
    defer { lock.unlock() }
    let candidates = rimeAPI.getCandidateList(session)
    if candidates != nil {
      return candidates!.map {
        CandidateWord(text: $0.text, comment: $0.comment)
      }
    }
    return []
  }

  public func isAsciiMode() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getOption(session, andOption: Self.asciiModeKey)
  }

  public func asciiMode(_ value: Bool) {
    lock.lock()
    defer { lock.unlock() }
    rimeAPI.setOption(session, andOption: Self.asciiModeKey, andValue: value)
  }

  public func getCandidate(index: Int, count: Int) -> [IRimeCandidate] {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getCandidateWith(Int32(index), andCount: Int32(count), andSession: session) ?? []
  }

  public func selectCandidate(index: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.selectCandidate(session, andIndex: Int32(index))
  }

  /// 忘掉这个候选词学来的词频。词库里本来有的词仍在，只是回到原来的位置
  @discardableResult
  public func deleteCandidate(index: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.deleteCandidate(session, andIndex: Int32(index))
  }

  /// 给输入方案里的脚本传一个值
  public func setProperty(_ name: String, value: String) {
    lock.lock()
    defer { lock.unlock() }
    rimeAPI.setProperty(session, name: name, value: value)
  }

  // index: 指candidates索引, 从0开始
  // count: 指每次获取的总数量
  // 注意: 举例每页10个候选字
  // 第一页: index = 0, count = 10
  // 第二页: index = 10, count = 10
  // 第二页: index = 20, count = 10
  // 以此类推
  public func candidateListWithIndex(index: Int, andCount count: Int) -> [CandidateWord] {
    lock.lock()
    defer { lock.unlock() }
    let candidates = rimeAPI.getCandidateWith(
      Int32(index), andCount: Int32(count), andSession: session
    )
    if candidates != nil {
      return candidates!.map {
        CandidateWord(text: $0.text ?? "", comment: $0.comment ?? "")
      }
    }
    return []
  }

  public func getInputKeys() -> String {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getInput(session)
  }

  public func getCommitText() -> String {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getCommit(session)!
  }

  public func cleanComposition() {
    // 键盘刚弹出、引擎还在启动时不等它，免得卡住界面
    guard lock.try() else { return }
    defer { lock.unlock() }
    guard isRunning() else { return }
    rimeAPI.cleanComposition(session)
  }

  public func status() -> IRimeStatus {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getStatus(session)
  }

  public func context() -> IRimeContext {
    lock.lock()
    defer { lock.unlock() }
    return rimeAPI.getContext(session)
  }

  /// 重新启动后恢复之前切换过的简繁
  public func restoreSimplifiedMode() {
    guard !currentSimplifiedModeKey.isEmpty else { return }
    setSimplifiedChineseMode(key: currentSimplifiedModeKey, value: currentSimplifiedModeValue)
  }

  public func getSchemas() -> [RimeSchema] {
    return rimeAPI.schemaList().map {
      RimeSchema(schemaId: $0.schemaId, schemaName: $0.schemaName)
    }
  }

  public func currentSchema() -> RimeSchema? {
    lock.lock()
    defer { lock.unlock() }
    let status = rimeAPI.getStatus(session)!
    return RimeSchema(schemaId: status.schemaId, schemaName: status.schemaName)
  }

  public func setSchema(_ schemaId: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    createSession()
    currentInputSchema = schemaId
    defer { markLocks() }
    return rimeAPI.selectSchema(session, andSchemaId: schemaId)
  }

  // 注意：用户目录必须存在 "default.coustom.yaml" 文件，调用才有效
  public func getAvailableRimeSchemas() -> [RimeSchema] {
    rimeAPI.getAvailableRimeSchemaList()
      .map { RimeSchema(schemaId: $0.schemaId, schemaName: $0.schemaName) }
  }

  public func getSelectedRimeSchema() -> [RimeSchema] {
    rimeAPI.getSelectedRimeSchemaList()
      .map { RimeSchema(schemaId: $0.schemaId, schemaName: $0.schemaName) }
  }

  public func selectRimeSchemas(_ schemas: [String]) -> Bool {
    rimeAPI.selectRimeSchemas(schemas)
  }

  public func getHotkeys() -> String {
    rimeAPI.getHotkeys()
  }

  public func getCaretPosition() -> Int {
    lock.lock()
    defer { lock.unlock() }
    return Int(rimeAPI.getCaretPosition(session))
  }

  public func setCaretPosition(_ position: Int) {
    lock.lock()
    defer { lock.unlock() }
    rimeAPI.setCaretPosition(Int32(position), withSession: session)
  }

  public func getConfigFileValue(configFileName: String, key: String) -> String? {
    guard let config = rimeAPI.openUserConfig(configFileName) else { return nil }
    let value = config.getString(key)
    config.close()
    return value
  }

  public func getStateLabel(option: String, state: Bool, abbreviated: Bool) -> String {
    lock.lock()
    defer { lock.unlock() }
    createSession()
    return rimeAPI.getStateLabelAbbreviated(session, optionName: option, state: state, abbreviated: abbreviated)
  }
}

extension Rime {
  private static let asciiModeKey = "ascii_mode"
  private static let simplifiedChineseKey = "simplification"
}
