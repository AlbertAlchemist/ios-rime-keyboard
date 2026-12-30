//
//  KeyboardMicrophone.swift
//
//  键盘扩展自己打不开麦克风，但键盘里的网页可以：网页在 WebKit 自己的进程里录音，
//  用的是主 App 已经拿到的麦克风权限。这里放一个看不见的网页，只负责录音，不联网。
//

import UIKit
import WebKit

@MainActor
final class KeyboardMicrophone: NSObject {
  /// 麦克风已打开；从叫它开到开好，系统用了多少毫秒
  var onStart: ((Int) -> Void)?
  /// 一段 16 kHz 单声道 16 位 PCM
  var onAudio: ((Data) -> Void)?
  /// 没能打开，或中途断了
  var onFail: ((String) -> Void)?

  private weak var host: UIView?
  private var webView: WKWebView?
  private var isLoaded = false
  private var wantsStart = false
  private var heartbeat: Timer?

  init(host: UIView) {
    self.host = host
  }

  /// 先把网页装好，不开麦克风。第一次说话时就不用现等
  func warmUp() {
    if webView == nil { load() }
  }

  func start() {
    wantsStart = true
    warmUp()
    if isLoaded { run() }
  }

  func stop() {
    wantsStart = false
    heartbeat?.invalidate()
    heartbeat = nil
    webView?.evaluateJavaScript("stop()")
  }

  /// 释放网页，键盘收起时调用
  func close() {
    stop()
    webView?.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
    webView?.removeFromSuperview()
    webView = nil
    isLoaded = false
  }

  private func load() {
    guard let host = host else { return }
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.userContentController.add(WeakMessageHandler(self), name: "mic")
    // 网页必须在视图里才能录音
    let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
    webView.alpha = 0.02
    webView.isUserInteractionEnabled = false
    webView.uiDelegate = self
    webView.navigationDelegate = self
    host.addSubview(webView)
    self.webView = webView
    // 录音要求网页来自安全地址；.invalid 是保留域名，不会真的访问
    webView.loadHTMLString(Self.page, baseURL: URL(string: "https://microphone.invalid/"))
  }

  private func run() {
    wantsStart = false
    webView?.evaluateJavaScript("start()")
    heartbeat?.invalidate()
    // 键盘被收起或崩溃后网页收不到这个信号，会自己关掉麦克风
    heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.webView?.evaluateJavaScript("alive = Date.now()") }
    }
  }

  fileprivate func receive(_ body: Any) {
    guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
    switch type {
    case "start": onStart?(message["data"] as? Int ?? 0)
    case "audio":
      if let text = message["data"] as? String, let data = Data(base64Encoded: text) { onAudio?(data) }
    case "fail":
      let name = message["data"] as? String ?? ""
      onFail?(name == "NotAllowedError" ? "没有麦克风权限" : "打不开麦克风（\(name)）")
    default: break
    }
  }

  private static let page = """
  <!doctype html><meta charset="utf-8"><script>
  let stream, context, source, node, alive = 0, watch, turn = 0;
  const post = (type, data) => window.webkit.messageHandlers.mic.postMessage({ type, data });
  function encode(samples) {
    const step = context.sampleRate / 16000, count = Math.floor(samples.length / step);
    const bytes = new Uint8Array(count * 2), view = new DataView(bytes.buffer);
    for (let i = 0; i < count; i++) {
      const from = Math.floor(i * step), to = Math.max(from + 1, Math.floor((i + 1) * step));
      let sum = 0;
      for (let j = from; j < to; j++) sum += samples[j];
      const value = Math.max(-1, Math.min(1, sum / (to - from)));
      view.setInt16(i * 2, value * 32767, true);
    }
    let text = "";
    for (let i = 0; i < bytes.length; i += 4096) text += String.fromCharCode.apply(null, bytes.subarray(i, i + 4096));
    return btoa(text);
  }
  async function start() {
    stop();
    const mine = turn, began = Date.now();
    alive = began;
    try {
      if (navigator.audioSession) navigator.audioSession.type = "play-and-record";
      // 消回声是打电话用的，每次都要另建一套处理，开得慢；听写不需要
      const opened = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
      if (mine !== turn) { opened.getTracks().forEach(track => track.stop()); return; }
      stream = opened;
      context = new AudioContext();
      await context.resume();
      if (mine !== turn) return;
      source = context.createMediaStreamSource(stream);
      node = context.createScriptProcessor(4096, 1, 1);
      node.onaudioprocess = event => post("audio", encode(event.inputBuffer.getChannelData(0)));
      source.connect(node);
      node.connect(context.destination);
      stream.getAudioTracks()[0].onended = () => { stop(); post("fail", "ended"); };
      watch = setInterval(() => { if (Date.now() - alive > 4000) stop(); }, 1000);
      post("start", Date.now() - began);
    } catch (error) {
      if (mine === turn) { stop(); post("fail", error.name || String(error)); }
    }
  }
  function stop() {
    turn++;
    clearInterval(watch);
    if (node) { node.onaudioprocess = null; node.disconnect(); }
    if (source) source.disconnect();
    if (stream) stream.getTracks().forEach(track => { track.onended = null; track.stop(); });
    if (context) context.close();
    if (navigator.audioSession) navigator.audioSession.type = "auto";
    stream = context = source = node = null;
  }
  </script>
  """
}

extension KeyboardMicrophone: WKNavigationDelegate, WKUIDelegate {
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    isLoaded = true
    if wantsStart { run() }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    close()
    onFail?("录音中断了")
  }

  func webView(
    _ webView: WKWebView,
    requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType,
    decisionHandler: @escaping (WKPermissionDecision) -> Void
  ) {
    decisionHandler(type == .microphone ? .grant : .deny)
  }
}

/// 避免网页与麦克风互相持有
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
  weak var target: KeyboardMicrophone?

  init(_ target: KeyboardMicrophone) {
    self.target = target
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    target?.receive(message.body)
  }
}
