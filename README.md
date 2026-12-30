# 阳

「阳」是一款开源的 iOS 中文输入法，**基于开源的[仓输入法（Hamster）](https://github.com/imfuxiao/Hamster)修改而来**，输入引擎是 [Rime／中州韻](https://github.com/rime/librime)。感谢仓的作者 [@imfuxiao](https://github.com/imfuxiao) 和各位贡献者，没有仓就没有这个项目。

这是个人维护的版本，**不是仓的官方版本**。遇到问题请在本仓库反馈，不要打扰原作者。

## 在仓的基础上加了什么

### 打字

- **直接手写**：不用切换键盘，在字母键上划一长笔就开始写，停笔后自动识别上屏，轻点仍是打字。写上屏的字也记进词频，下次打它的拼音，排在常用字和打过的字后面、没打过的字前面。没打过的字会标上拼音，多音字把最常用的读音放前面。识别用系统自带的手写识别，需要 iOS 27
- **快打不吞键**：手指滑动、两键重叠、同一个键连按、按在键缝里，都不会丢字母
- **减少打着字跳回系统键盘**：修掉了几处会让键盘崩溃的问题；正在用的打字记忆放在键盘自己的目录里，收起后放开所有占着的文件，免得被系统结束；每次收起后存一份给 App 部署、同步和备份用
- **候选页自动收起**：在展开的候选页里选完整句拼音，键盘自己回来
- **长按整理候选词**：长按候选词开始抖动，像整理主屏幕一样拖动换位置，以后打同样的拼音就按这个顺序；点右上角的减号忘掉这个词的词频。点空白处结束
- **按键纠错**：按偏到旁边的键时，把每一下的落点和词表放在一起，整串判断想打什么，有把握就直接作首选。中文全拼 26 键和英文都管；英文还会改打反、多打、少打的字母，补上 don't 的撇号。改得不对，马上按一下删除就变回原来打的，这一串以后不再改。每个键都按得很正、只打声母的简拼、自己常打的英文单词，都不动。可以在 App 里关掉，或只排在第二个
- **白霜词库**：Release 里的安装包自带最新的[白霜拼音](https://github.com/gaboolic/rime-frost)，也可以导入自己的 Rime 方案
- **万象语言模型开关**：在 App 的「语言模型」里打开，自动下载（366 MB）并启用[万象语言模型](https://github.com/amzxyz/RIME-LMDG)，打整句时选字更准。试过 120 句日常句子，首选完全正确的从 101 句增加到 111 句，也有个别句子变差。随时能关掉换回，词库和打字记录不动。模型作者 amzxyz，CC BY 4.0
- **Apple 智能校准**：默认关闭，在 App 的「语言模型」或键盘的「更多」里打开。打字停顿时，用手机自带的 Apple 智能模型看前文，在同音的写法里挑合适的；打整句时会把句子里的词逐个换成同音的来比较。整句、他她它，还有够常用的词直接排第一；没把握的不动首选，跟在自己选过的词后面，留在第一行。光标前面没有字时不问。全在手机上完成，打字不等它；手动固定的顺序优先。需要支持 Apple 智能的 iPhone 和 iOS 26
- **英文也有补全和记忆**：打过两次的词排到前面，包括词表里没有的人名和术语
- **联想和诗词**：上屏后联想下一个词，跟着个人习惯调整；打诗句能接出下一句
- 以上三项的脚本在 [`Resources/rime-addon`](Resources/rime-addon)，也能单独用在白霜上

### 语音与翻译

- **按住空格说话**：在键盘里直接录音，边说边出字，松开后上屏，上滑取消。松开就回到键盘，字先带下划线留着，硅基流动的结果来了再换；这时接着打字、点输入框或直接发送，就用当时的字。移动光标改为在空格上左右滑
- **三种识别方式**：默认「苹果＋硅基」，说话时苹果在手机上实时出字，松手后苹果先重听一遍补准标点，录音再发到硅基流动，换成更准的结果；没网、没填 Key 或等太久就留下苹果的。也可以只用「苹果本地」（不联网、不用 Key）或只用「硅基流动」。苹果识别需要 iOS 26，并在 App 的「翻译与语音」里下载一次语音模型；没下载或出错时自动改用硅基流动
- **边打边译**：点「翻译」后照常打字，译文直接写进原来的输入框，跟着输入更新
- **默认离线翻译**：用苹果的翻译在手机上译，不联网、不要钱。要 iOS 26 以上，先在 App 里下载中英、中日语言包
- **也能用自己的 API Key**：翻译可选硅基流动（免费）、OpenAI、Claude、Gemini、DeepSeek，或别的兼容 OpenAI 格式的服务，默认用各家最便宜的模型。语音识别用硅基流动。Key 只存在手机钥匙串里，用在线服务时，录音和文字会发给你选的服务商

### 界面与手感

- **苹果风格布局**，补上了表情键盘，候选栏不透明
- **皮肤**：选一张照片、裁一下就是一个皮肤。每种颜色（浅色深色分开）、按键底图、单个键、圆角、震动、按键音、字体都能调，工具栏和按键布局也能跟着皮肤换。皮肤是共享文件夹 `Skins` 里的一个 `skin.yaml` 加图片，改了马上生效，不用重新编译；电脑上的 AI 可以通过 MCP 直接做皮肤，并让键盘画一张现在的样子回来检查。键盘的浅色和深色可以跟着系统，也可以固定用一种。写法见 [SkinGuide.swift](Packages/HamsterKeyboardKit/Sources/Assistant/SkinGuide.swift)
- **按键字体**：按键上的字可以换成 Journal（[Fontourist](https://www.fontourist.com/font/journal/) 的手写字体，免费，第一次选时从作者网站下载）、衬线、圆体、手机自带和苹果提供下载的各种中英文字体，或自己导入的字体文件。只为好看，候选词不变，默认是原版
- **苹果键盘的按键震动**：震动强度调到「苹果」一档，使用系统键盘的震动模板；取不到时退回普通轻震
- **工具栏自选**：表情、剪贴板历史、文字编辑、中英、语音、翻译、简繁、设置、收起，靠右小小一排，放哪些、怎么排都能改，其余收在「更多」里
- **图标**是《说文》小篆的「阳」

### 自动更新

- **白霜词库**：每月检查一次官方新版，核对校验值后只换有变化的文件。打字记录、自定义短语、自己加的词库和设置都不动；换完会试打一次，打不出字就退回旧版
- **模型**：每月核对一次[名单](models.json)，有新的先试用、成功才换，自己另选的不动。硅基流动只在免费模型里换，不会换到收费的；其他几家换成最便宜里最新的

### 给爱折腾的人

- **Tailscale + Loon 自动续签**：免费签名七天过期，这套办法让手机开着 Loon 就能自己续签，不用电脑。思路、步骤和配置见 [docs/auto-renew.md](docs/auto-renew.md)
- **MCP 入口**：在 App 里打开后，电脑上的 AI 可以通过 `http://手机地址:47866/mcp`（要带令牌）改词库、方案、布局、皮肤、字体、外观和各项设置，还能试打、看键盘截图。App 里有给 Claude Code、Codex、Antigravity、Cursor、VS Code 的现成写法，点一下就复制。API Key、服务地址和 MCP 自己的权限只能在手机上改。默认关闭，App 要开在前台
- **联网调试**：电脑上运行 `python3 scripts/style-server.py`，改 `scripts/style.yaml` 保存后，键盘一两秒内换上新样式，不用重新编译。默认关闭
- **免费 Apple ID 也能签名**：去掉了 iCloud，应用标识也改了，可以和仓同时安装
- **Mac 续签脚本**：`scripts/mac-renew.sh`，在 Mac 上定期重新签名安装

## 安装与编译

- 在 [Releases](https://github.com/AlbertAlchemist/ios-rime-keyboard/releases) 下载 IPA，用自己的 Apple ID 签名安装（如 SideStore）。第一次打开要等一会儿编译词库
- **更新不用电脑**：在 SideStore 里选从 URL 安装，填 `https://github.com/AlbertAlchemist/ios-rime-keyboard/releases/latest/download/mykeys.app.ipa`，这个地址始终是最新版。直接覆盖安装，打字记录、词库和设置都会保留；不要先删掉旧的
- 自己编译见下面的「如何编译运行」
- **直接手写要用带 iOS 27 SDK 的 Xcode（Swift 6.4 以上）编译才有**，用旧版 Xcode 编译（GitHub Actions 的安装包也是）时这个功能会自动去掉，其余不受影响。苹果本地语音识别要 Swift 6.2 以上，离线翻译要 Swift 6.3 以上
- 手写标注的读音整理自 [pypinyin](https://github.com/mozillazg/python-pinyin)（MIT），先后按白霜词库的用量排
- 「苹果」震动用到了系统的私有接口，因此不适合上架 App Store
- 语音、翻译、剪贴板和震动需要在系统设置里给键盘打开「允许完全访问」

## 许可证

沿用原项目的许可证安排，见 [LICENSING.md](LICENSING.md)、[LICENSE.txt](LICENSE.txt) 和 [LICENSES/GPL-3.0.txt](LICENSES/GPL-3.0.txt)。原作者与历史贡献者见 [AUTHORS.md](AUTHORS.md)。

---

下面是原项目的说明。

---

# 「仓」输入法

一款基于「[中州韻輸入法引擎／Rime Input Method Engine](https://github.com/rime/librime)」的 iOS 版本输入法.

## 许可证（License）

MIT 授权限于相关权利人已按 MIT 授权的内容。历史贡献已有的 GPL-3.0 授权继续有效，补充 MIT 授权的征询见 [#802](https://github.com/imfuxiao/Hamster/issues/802)。第三方组件及代码适用各自的许可证。

- [LICENSE.txt](LICENSE.txt) — MIT 许可证正文及适用范围
- [LICENSES/GPL-3.0.txt](LICENSES/GPL-3.0.txt) — 历史 GPL-3.0 许可证正文
- [LICENSING.md](LICENSING.md) — 许可证变更历史及补充授权说明
- [AUTHORS.md](AUTHORS.md) — 项目作者及历史贡献者名单

# 如何编译运行

1. 构建共享配置与默认内置方案（`SharedSupport.zip` 与 `wanxiang-mini.zip`）：

```sh
make schema
```

2. Xcode 打开项目并运行（我个人使用的开发环境 Intel X86，MacOS 14，XCode 15）：

```sh
xed .
```

# 第三方库与内置方案

仓输入法的功能的开发离不开这些开源项目：

* [librime](https://github.com/rime/librime) (BSD-3-Clause)
* [librime-octagram](https://github.com/lotem/librime-octagram) (BSD-3-Clause)
* [librime-lua](https://github.com/hchunhui/librime-lua) (BSD-3-Clause)
* [OpenCC](https://github.com/BYVoid/OpenCC) (Apache-2.0)
* [Boost](https://github.com/boostorg/boost) (BSL-1.0)
* [glog](https://github.com/google/glog) (BSD-3-Clause)
* [LevelDB](https://github.com/google/leveldb) (BSD-3-Clause)
* [marisa-trie](https://github.com/s-yata/marisa-trie) (BSD-2-Clause / LGPL-2.1)
* [yaml-cpp](https://github.com/jbeder/yaml-cpp) (MIT License)
* [rime-base-shared-support](https://github.com/imfuxiao/rime-base-shared-support) (MIT License)
* [rime-wanxiang（万象拼音）](https://github.com/amzxyz/rime-wanxiang) / [wanxiang-mini](https://github.com/imfuxiao/wanxiang-mini) (CC BY 4.0)
* [KeyboardKit](https://github.com/KeyboardKit/KeyboardKit.git) (MIT License)
* [Runestone](https://github.com/simonbs/Runestone.git) (MIT License)
* [tree-sitter](https://github.com/tree-sitter/tree-sitter) (MIT License)
* [ProgressHUD](https://github.com/relatedcode/ProgressHUD) (MIT License)
* [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (MIT License)
* [Yams](https://github.com/jpsim/Yams) (MIT License)
* [GCDWebServer](https://github.com/swisspol/GCDWebServer) (BSD-3-Clause)
* [filebrowser](https://github.com/filebrowser/filebrowser) (Apache-2.0)

# 致谢

感谢 TF 版本交流群中的 @一梦浮生，@CZ36P9z9 等等伙伴对测试版本的反馈与帮助，也感谢 @王牌饼干 为输入法制作的工具。

# AppStore

<a href="https://apps.apple.com/cn/app/%E4%BB%93%E8%BE%93%E5%85%A5%E6%B3%95/id6446617683?itscg=30200&amp;itsct=apps_box_appicon" style="width: 170px; height: 170px; border-radius: 22%; overflow: hidden; display: inline-block; vertical-align: middle;"><img src="https://is4-ssl.mzstatic.com/image/thumb/Purple126/v4/16/b3/b8/16b3b836-12aa-206a-f849-79e37bf6528c/AppIcon-0-1x_U007emarketing-0-10-0-85-220.png/540x540bb.jpg" alt="仓输入法" style="width: 170px; height: 170px; border-radius: 22%; overflow: hidden; display: inline-block; vertical-align: middle;"></a>

<a href="https://apps.apple.com/cn/app/%E4%BB%93%E8%BE%93%E5%85%A5%E6%B3%95/id6446617683?itsct=apps_box_badge&amp;itscg=30200" style="display: inline-block; overflow: hidden; border-radius: 13px; width: 250px; height: 83px;"><img src="https://tools.applemediaservices.com/api/badges/download-on-the-app-store/black/en-us?size=250x83&amp;releaseDate=1680912000" alt="Download on the App Store" style="border-radius: 13px; width: 250px; height: 83px;"></a>
