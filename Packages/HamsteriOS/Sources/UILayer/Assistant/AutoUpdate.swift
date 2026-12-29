//
//  AutoUpdate.swift
//
//  每月检查一次白霜词库和翻译、语音模型，有新的就换上。打字记录和自己的设置不动。
//

import BackgroundTasks
import Foundation
import HamsterKeyboardKit
import HamsterKit
import OSLog
import ProgressHUD
import RimeKit
import UIKit

@MainActor
public final class AutoUpdate: ObservableObject {
  public static let shared = AutoUpdate()
  private static let taskID = "mykeys.app.update"
  private static let interval: TimeInterval = 30 * 86400

  @Published private(set) var isRunning = false
  @Published private(set) var note = AssistantSettings.updateNote

  private var folder: URL { FileManager.sandboxUserDataDirectory }
  /// 更新到一半留下的旧文件。平时没有；有就说明上次没做完
  private let backup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("frost-backup")

  private var usesFrost: Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent("rime_frost.schema.yaml").path) }
  var frostVersion: String { usesFrost ? FrostUpdate.installed(in: folder) : "" }

  // MARK: 什么时候检查

  /// 打开 App、快捷指令、系统后台都走这里：满一个月，而且连着 Wi-Fi 才查
  public func runIfDue() async {
    guard !isRunning, !LanguageModelSwitch.shared.isBusy, !UserDefaults.standard.isFirstRunning else { return }
    recover()
    guard AssistantSettings.updatesFrost || AssistantSettings.updatesModels,
          Date().timeIntervalSince(AssistantSettings.lastUpdateCheck) > Self.interval, Self.hasWiFi() else { return }
    await run()
  }

  public func run() async {
    guard !isRunning, !LanguageModelSwitch.shared.isBusy else { return }
    isRunning = true
    defer { isRunning = false }
    var notes: [String] = [], failed = false
    if AssistantSettings.updatesFrost {
      do { notes.append(try await updateFrost()) }
      catch {
        failed = true
        notes.append("白霜没更新成：\(error.localizedDescription)")
      }
    }
    if AssistantSettings.updatesModels { notes.append(await ModelUpdate.run()) }
    // 没成功的过一天再试
    AssistantSettings.lastUpdateCheck = failed ? Date().addingTimeInterval(86400 - Self.interval) : Date()
    let date = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
    note = ([date] + notes).joined(separator: "\n")
    AssistantSettings.updateNote = note
  }

  /// 开着 VPN 时系统只说“走 VPN”，所以直接看 Wi-Fi 网卡有没有地址
  static func hasWiFi() -> Bool {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return false }
    defer { freeifaddrs(list) }
    return sequence(first: list, next: { $0?.pointee.ifa_next }).contains {
      guard let item = $0?.pointee, let address = item.ifa_addr else { return false }
      return String(cString: item.ifa_name) == "en0" && address.pointee.sa_family == UInt8(AF_INET)
    }
  }

  // MARK: 白霜

  private func updateFrost() async throws -> String {
    guard usesFrost else { return "没有在用白霜，跳过词库" }
    let release = try await FrostUpdate.latest()
    guard release.version != frostVersion else { return "白霜已是最新（\(release.version)）" }
    let isVisible = UIApplication.shared.applicationState == .active
    if isVisible { ProgressHUD.animate("正在下载白霜 \(release.version)……", interaction: false) }
    defer { if isVisible { ProgressHUD.dismiss() } }
    let source = try await FrostUpdate.download(release)
    defer { try? FileManager.default.removeItem(at: source) }
    if isVisible { ProgressHUD.animate("正在换上白霜 \(release.version)，打字记录会保留……", interaction: false) }
    // 让提示先显示出来
    try? await Task.sleep(nanoseconds: 300_000_000)
    let count: Int
    do {
      count = try FrostUpdate.apply(source, version: release.version, to: folder, backup: backup)
      try deploy()
      guard works() else { throw FrostUpdate.Problem("新版打不出字，已经退回旧版") }
    } catch {
      recover()
      throw error
    }
    try? FileManager.default.removeItem(at: backup)
    return "白霜更新到 \(release.version)，换了 \(count) 个文件"
  }

  /// 退回更新前的文件，重新部署
  private func recover() {
    guard FileManager.default.fileExists(atPath: backup.path) else { return }
    do {
      try FrostUpdate.restore(backup, to: folder)
      try deploy()
    } catch { Logger.statistics.error("frost recover error: \(error)") }
  }

  func deploy() throws {
    let container = HamsterAppDependencyContainer.shared
    var configuration = container.configuration
    // 部署会拿 App 里的副本盖掉键盘的，所以不管开关怎么设，都先把键盘里的打字记录取回来
    var rime = configuration.rime ?? RimeConfiguration()
    rime.overrideDictFiles = false
    rime.regexOnOverrideDictFiles = Array(Set((rime.regexOnOverrideDictFiles ?? []) + ["^.*[.]userdb.*$", "^.*habit[.]txt$"]))
    configuration.rime = rime
    try container.rimeContext.deployment(configuration: &configuration)
    container.configuration = configuration
  }

  /// 真的打一次字
  func works() -> Bool {
    guard usesFrost else { return true }
    Rime.shared.start(Rime.createTraits(sharedSupportDir: FileManager.sandboxSharedSupportDirectory.path, userDataDir: folder.path))
    defer { Rime.shared.shutdown() }
    Rime.shared.createSession()
    guard Rime.shared.setSchema("rime_frost") else { return false }
    Rime.shared.asciiMode(false)
    "nihao".forEach { _ = Rime.shared.inputKey(String($0)) }
    defer { Rime.shared.cleanComposition() }
    return Rime.shared.candidateList().prefix(5).contains { $0.text == "你好" }
  }

  // MARK: 系统后台

  /// 要在启动时登记。系统会挑充电、联网的时候叫醒，不保证准时
  public func registerBackgroundTask() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: .main) { task in
      MainActor.assumeIsolated {
        let work = Task { @MainActor in
          await AutoUpdate.shared.runIfDue()
          AutoUpdate.shared.schedule()
          task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
      }
    }
  }

  public func schedule() {
    let request = BGProcessingTaskRequest(identifier: Self.taskID)
    request.requiresNetworkConnectivity = true
    request.requiresExternalPower = true
    request.earliestBeginDate = max(Date().addingTimeInterval(3600), AssistantSettings.lastUpdateCheck.addingTimeInterval(Self.interval))
    try? BGTaskScheduler.shared.submit(request)
  }
}
