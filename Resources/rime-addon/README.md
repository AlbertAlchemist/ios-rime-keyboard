# 输入功能脚本

装在[白霜拼音](https://github.com/gaboolic/rime-frost)上的 Lua 脚本和数据。`python3 scripts/frost-pack.py 输出.zip` 会下载官方白霜（核对校验值），和这里的文件合成一个方案包，Release 里的安装包用的就是它。

| 功能 | 文件 |
|---|---|
| 英文状态的补全、拼写纠错 | `en_mode*.lua`、`en_words.txt`、`en_bigrams.txt` |
| 英文记忆：打过两次的词（包括词表里没有的人名、术语）排到前面，60 天不用减半 | `en_user.lua` |
| 上屏后联想下一个词，按个人习惯调整顺序 | `predict*.lua`、`habit.lua`、`zh_next.txt`、`zh_end.txt` |
| 诗词：打声母或整句，接下一句 | `poem*.lua`、`poem*.txt` |
| 更多表情 | `opencc/emoji_plus.*` |

打字习惯只存在手机上的 `lua/habit.txt` 和 `lua/en_habit.txt`，仓库和安装包里都没有这两个文件，删掉就清空。含数字或 `@` 的内容不会记。

## 数据来源

- 中文联想：由白霜词库和 fcitx 语言模型统计得出（GPL-3.0）
- 英文词表：[Peter Norvig 整理的词频](https://norvig.com/ngrams/)、[FrequencyWords](https://github.com/hermitdave/FrequencyWords)（CC BY-SA 4.0）、白霜的英文词典
- 诗词：[chinese-poetry](https://github.com/chinese-poetry/chinese-poetry)（MIT）
- 表情：在白霜的表情表上补充

脚本按 GPL-3.0 发布。
