# 阳

基于[仓输入法](https://github.com/imfuxiao/Hamster)修改的个人版本，不是官方版本，问题请不要反馈给原作者。

- 改了应用标识，可以和仓同时安装
- 去掉 iCloud，免费 Apple ID 也能签名
- 安装包由 GitHub Actions 编译
- 工具栏默认只留剪贴板、编辑、中英、收起，其余在「更多」里；放哪些、怎么排在 App 的「工具栏」里改
- 边打边译：点翻译后照常打字，译文直接出现在原来的输入框里，跟着输入更新
- 按键纠错：按在两键交界处时按拼音判断是哪个键；打错了旁边的键，候选里补上换键后的结果。两层各有开关，只用于全拼 26 键
- 语音边说边出字；翻译和语音的模型可以在 App 里从服务商的列表中选
- MCP：在 App 里打开后，电脑上的 AI 可以通过 `http://手机地址:47866/mcp`（要带令牌）改词库、方案、布局、外观和设置，App 要开在前台
- 联网调试：电脑上运行 `python3 scripts/style-server.py`，改 `scripts/style.yaml` 保存后，键盘一两秒内换上新样式，不用重新编译；默认关闭，在 App 的「联网调试」里打开
- 图标是《说文》小篆的「阳」
- 按住空格说话：在键盘里直接录音，松开后识别上屏，上滑取消；移动光标改为直接在空格上左右滑
- 翻译与语音识别用你自己的 API Key（默认硅基流动，可换成其他兼容 OpenAI 格式的服务），在 App 的「翻译与语音」里填写，Key 只存在手机钥匙串里
- 默认苹果风格布局，补上了表情键盘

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
