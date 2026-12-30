//
//  LanguageModelViewController.swift
//
//  万象语言模型的开关：下载、启用、切回。
//

import HamsterKeyboardKit
import HamsterKit
import ProgressHUD
import SwiftUI
import UIKit

@MainActor
final class LanguageModelSwitch: ObservableObject {
  static let shared = LanguageModelSwitch()

  @Published private(set) var isOn = false
  @Published private(set) var isDownloaded = false
  @Published private(set) var isBusy = false
  /// 下载到哪了；没在下载时为空
  @Published private(set) var progress: (done: Int64, total: Int64)?
  @Published private(set) var problem = ""

  private var download: RemoteResourceDownloadService?
  private var folder: URL { FileManager.sandboxUserDataDirectory }
  private var schemas: [String] { HamsterAppDependencyContainer.shared.rimeContext.selectSchemas.map(\.schemaId) }

  func refresh() {
    isOn = WanxiangModel.isOn(schemas, in: folder)
    isDownloaded = WanxiangModel.isDownloaded(in: folder)
  }

  func set(_ on: Bool) async {
    await work {
      self.isOn = on
      if on, !WanxiangModel.isDownloaded(in: self.folder) { try await self.fetch() }
      try await self.apply(on)
    }
  }

  func cancel() { download?.cancel() }

  func delete() async {
    await work {
      try WanxiangModel.turnOff(in: self.folder)
      try FileManager.default.removeItem(at: self.folder.appendingPathComponent(WanxiangModel.file))
      try await self.deploy("正在删除……")
    }
  }

  private func work(_ body: @escaping () async throws -> Void) async {
    guard !isBusy else { return }
    guard !AutoUpdate.shared.isRunning else { return problem = "正在更新词库，等它完成再试" }
    isBusy = true
    problem = ""
    do { try await body() }
    catch RemoteResourceDownloadService.DownloadError.cancelled {}
    catch { problem = error.localizedDescription }
    isBusy = false
    refresh()
  }

  private func fetch() async throws {
    let space = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    if let space, space < 1 << 30 { throw FrostUpdate.Problem("手机空间不够，至少要留出 1 GB") }
    progress = (0, 0)
    // 锁屏会断开下载
    UIApplication.shared.isIdleTimerDisabled = true
    defer {
      progress = nil
      download = nil
      UIApplication.shared.isIdleTimerDisabled = false
    }
    let service = RemoteResourceDownloadService()
    download = service
    let checksum = await WanxiangModel.checksum()
    var failure: Error?
    for url in WanxiangModel.urls {
      let service = failure == nil ? service : RemoteResourceDownloadService()
      download = service
      do {
        let result = try await service.download(item: RemoteResourceItem(name: "万象语言模型", downloadURL: url)) { [weak self] _, done, total in
          DispatchQueue.main.async { if self?.progress != nil { self?.progress = (done, total) } }
        }
        defer { try? FileManager.default.removeItem(at: result.localURL) }
        let folder = self.folder
        try await Task.detached { try WanxiangModel.install(result.localURL, checksum: checksum, in: folder) }.value
        return
      } catch RemoteResourceDownloadService.DownloadError.cancelled {
        throw RemoteResourceDownloadService.DownloadError.cancelled
      } catch { failure = error }
    }
    throw FrostUpdate.Problem("没下载成：\(failure?.localizedDescription ?? "")")
  }

  private func apply(_ on: Bool) async throws {
    guard on else {
      try WanxiangModel.turnOff(in: folder)
      return try await deploy("正在换回原来的模型……")
    }
    do {
      let changed = try WanxiangModel.turnOn(schemas, in: folder)
      try await deploy("正在启用万象……")
      for schema in changed {
        let built = try String(contentsOf: folder.appendingPathComponent("build/\(schema).schema.yaml"), encoding: .utf8)
        guard built.contains(WanxiangModel.name) else { throw FrostUpdate.Problem("没能启用，已经换回原来的模型") }
      }
      guard AutoUpdate.shared.works() else { throw FrostUpdate.Problem("启用后打不出字，已经换回原来的模型") }
    } catch {
      try? WanxiangModel.turnOff(in: folder)
      try? await deploy("正在换回原来的模型……")
      throw error
    }
  }

  private func deploy(_ text: String) async throws {
    ProgressHUD.animate(text, interaction: false)
    defer { ProgressHUD.dismiss() }
    // 让提示先显示出来
    try? await Task.sleep(nanoseconds: 300_000_000)
    try AutoUpdate.shared.deploy()
  }
}

final class LanguageModelViewController: UIHostingController<LanguageModelView> {
  init() {
    super.init(rootView: LanguageModelView())
    title = "语言模型"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

struct LanguageModelView: View {
  @ObservedObject private var model = LanguageModelSwitch.shared
  @State private var asksToDownload = false
  @State private var asksToDelete = false

  @State private var usesApple = AssistantSettings.usesAppleJudge
  private var appleProblem: String? { AppleIntelligence.problem }

  var body: some View {
    Form {
      Section {
        Toggle("Apple 智能校准", isOn: $usesApple)
          .onChange(of: usesApple) { AssistantSettings.usesAppleJudge = $0 }
        if let problem = appleProblem { Text(problem).font(.footnote).foregroundColor(.orange) }
        if usesApple, !AssistantSettings.appleJudgeNote.isEmpty {
          Text("最近一次：\(AssistantSettings.appleJudgeNote)").font(.footnote).foregroundColor(.secondary)
        }
      } footer: {
        Text("打字停顿时，用手机自带的 Apple 智能模型看一眼前文，在同音的写法里挑合适的，挑中的带一个小星星。整句、他她它，还有够常用的词，直接排第一。没把握的不动首选，跟在你选过的词后面，留在第一行。\n\n全在手机上完成，不联网。打字不会等它，继续打就作废。手动固定的顺序始终在它前面。它偶尔也会挑错。键盘的「更多」里也有这个开关。")
      }
      Section {
        Toggle("万象语言模型", isOn: Binding(get: { model.isOn }, set: { on in
          if on, !model.isDownloaded { asksToDownload = true } else { Task { await model.set(on) } }
        }))
        .disabled(model.isBusy)
        if let progress = model.progress {
          VStack(alignment: .leading, spacing: 8) {
            if progress.total > 0 { ProgressView(value: Double(progress.done), total: Double(progress.total)) } else { ProgressView() }
            HStack {
              Text(progress.total > 0 ? "\(progress.done >> 20) / \(progress.total >> 20) MB，请不要离开本 App" : "正在连接……")
                .font(.footnote).foregroundColor(.secondary)
              Spacer()
              Button("取消") { model.cancel() }.font(.footnote)
            }
          }
        }
        if !model.problem.isEmpty { Text(model.problem).font(.footnote).foregroundColor(.red) }
      } footer: {
        Text("打整句拼音时选字更准。试过 120 句日常句子，首选完全正确的从 101 句增加到 111 句，也有个别句子变差。\n\n第一次打开要下载 366 MB。关掉就换回原来的模型，词库、打字记录和其他设置都不动。换了输入方案后，要关掉再开一次。")
      }
      if model.isDownloaded, !model.isOn {
        Section {
          Button("删除下载的模型", role: .destructive) { asksToDelete = true }.disabled(model.isBusy)
        } footer: {
          Text("腾出 366 MB。留着的话，再次打开不用重新下载。")
        }
      }
      Section {
        Link("万象语言模型的主页", destination: URL(string: "https://github.com/amzxyz/RIME-LMDG")!)
      } footer: {
        Text("作者 amzxyz，按 CC BY 4.0 许可使用，没有改动。")
      }
    }
    .onAppear { usesApple = AssistantSettings.usesAppleJudge; if !model.isBusy { model.refresh() } }
    .alert("下载万象语言模型？", isPresented: $asksToDownload) {
      Button("下载") { Task { await model.set(true) } }
      Button("取消", role: .cancel) {}
    } message: {
      Text(AutoUpdate.hasWiFi() ? "大小 366 MB，下载完自动启用。" : "大小 366 MB。现在没有连 Wi-Fi，会用手机流量。")
    }
    .alert("删除下载的模型？", isPresented: $asksToDelete) {
      Button("删除", role: .destructive) { Task { await model.delete() } }
      Button("取消", role: .cancel) {}
    }
  }
}
