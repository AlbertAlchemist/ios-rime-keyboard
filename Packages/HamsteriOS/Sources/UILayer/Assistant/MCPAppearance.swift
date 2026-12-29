//
//  MCPAppearance.swift
//
//  让 AI 做皮肤、换字体、看效果的工具。
//

import HamsterKeyboardKit
import HamsterKit
import UIKit

extension MCPService {
  static func appearanceTools() -> [MCPTool] {
    [
      MCPTool("get_skin_format", "看皮肤文件怎么写：所有项目、按键名字和一个例子。做皮肤前先看", isReadOnly: true) { _ in Skin.guide },
      MCPTool("list_skins", "列出皮肤，标出正在用的", isReadOnly: true) { _ in
        let current = SkinStore.current
        return json(SkinStore.list().map { ["id": $0, "name": (try? SkinStore.load($0).name) ?? "", "isCurrent": $0 == current, "problems": problems($0)] as [String: Any] })
      },
      MCPTool("get_skin", "读一个皮肤的 skin.yaml", ["id": "皮肤编号，见 list_skins"], isReadOnly: true) { try SkinStore.text($0.text("id")) },
      MCPTool("set_skin", "新建或整份替换一个皮肤，马上生效。返回写错的地方，没有就是全对。只改一处可以用 edit_file 改 skins/编号/skin.yaml", ["id": "皮肤编号，也是文件夹名", "yaml": "整份 skin.yaml，格式见 get_skin_format", "use?!": "同时换上，默认 true"]) { arguments in
        let id = try arguments.text("id"), found = try SkinStore.save(arguments.text("yaml"), as: id)
        if arguments["use"] as? Bool ?? true { try SkinStore.use(id) }
        return found.isEmpty ? "已保存" : "已保存，但这些地方不对：\n" + found.joined(separator: "\n")
      },
      MCPTool("use_skin", "换皮肤。编号写空的换回原版", ["id": "皮肤编号"]) { arguments in
        let id = try arguments.text("id")
        try SkinStore.use(id.isEmpty ? nil : id)
        return "已换上"
      },
      MCPTool("add_skin_image", "给皮肤加一张图，自动缩到合适的大小，返回文件名，写进 skin.yaml 用。给网址或 base64 都行", ["id": "皮肤编号，没有就新建", "name": "用途，如 background、key、space", "url?": "图片网址，手机要能打开，电脑上开个网页服务也可以", "base64?": "图片内容", "maxPixels?#": "长边最多几个像素，默认背景 1400，其他 600"]) { arguments in
        let id = try arguments.text("id"), name = try arguments.text("name")
        guard !id.isEmpty, !id.contains("/"), !id.hasPrefix("."), !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { throw MCPError("id 和 name 不能是空的，也不能有 / 或以 . 开头") }
        var data = (arguments["base64"] as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
        if let text = arguments["url"] as? String {
          guard let url = URL(string: text), ["http", "https"].contains(url.scheme) else { throw MCPError("网址要以 http 或 https 开头") }
          data = try await URLSession.shared.data(from: url).0
        }
        guard let image = data.flatMap(UIImage.init(data:)) else { throw MCPError("没拿到图片，或者读不懂") }
        let limit = arguments["maxPixels"] as? Int ?? (name.hasPrefix("background") ? 1400 : 600)
        let file = try SkinStore.add(image, to: id, name: name, maxPixels: CGFloat(min(max(limit, 16), 2000)))
        if !SkinStore.list().contains(id) { try SkinStore.save(Skin(name: id), as: id) }
        return file
      },
      MCPTool("preview_keyboard", "把键盘现在的样子画成图返回，改完外观用它检查", ["dark?!": "深色模式，默认浅色"], isReadOnly: true, content: { arguments in
        let isDark = arguments["dark"] as? Bool ?? false
        guard let data = await MainActor.run(body: { KeyboardSnapshot.image(dark: isDark)?.pngData() }) else { throw MCPError("没画出来") }
        return [.image(data)]
      }),
      MCPTool("list_fonts", "列出能用的按键字体。isReady 为 false 的是苹果提供、还没下载的", isReadOnly: true) { _ in
        let fixed = [KeyboardFonts.system, KeyboardFonts.journal, KeyboardFonts.rounded].map { KeyboardFonts.Choice(id: $0, title: KeyboardFonts.title($0), isReady: !KeyboardFonts.needsDownload($0)) }
        let own = KeyboardFonts.selected
        return json([
          "selected": own ?? "",
          "active": KeyboardFonts.active,
          "fonts": (fixed + KeyboardFonts.imported() + KeyboardFonts.installed() + KeyboardFonts.downloadable(chinese: false) + KeyboardFonts.downloadable(chinese: true)).map { ["id": $0.id, "title": $0.title, "isReady": $0.isReady] as [String: Any] },
        ])
      },
      MCPTool("set_font", "换按键上的字的字体，候选词不变。没下载的会让手机从苹果下载。写空的表示跟随皮肤。自己的字体文件先用 write_file 写进 fonts", ["id": "字体编号，见 list_fonts"]) { arguments in
        let id = try arguments.text("id")
        guard id.isEmpty || KeyboardFonts.exists(id) else { throw MCPError("没有这个字体") }
        let isReady = await withCheckedContinuation { reply in
          DispatchQueue.main.async { KeyboardFonts.prepare(id, download: true) { reply.resume(returning: $0) } }
        }
        guard isReady else { throw MCPError("没下载成，看看手机的网络") }
        KeyboardFonts.selected = id.isEmpty ? nil : id
        await KeyFont.shared.refresh()
        AppearanceSignal.post()
        return "已换成 \(KeyboardFonts.title(KeyboardFonts.active))"
      },
    ]
  }

  private static func problems(_ id: String) -> [String] {
    do { return try Skin.problems(SkinStore.text(id), in: SkinStore.folder(id)) } catch { return [error.localizedDescription] }
  }
}
