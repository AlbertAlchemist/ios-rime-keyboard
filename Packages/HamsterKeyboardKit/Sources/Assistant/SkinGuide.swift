//
//  SkinGuide.swift
//
//  皮肤文件的说明，AI 通过 MCP 读到的就是这一份。加了新项目要在这里补上。
//

public extension Skin {
  static let guide = """
  皮肤是共享文件夹 Skins 里的一个文件夹：skin.yaml 加上图片。所有项目都可以不写，不写就和原版一样。改完马上生效。
  颜色写成 "#RRGGBB" 或 "#RRGGBBAA"（AA 是不透明度），要加引号。图片写文件名，放在同一个文件夹里，png、jpg、heic、webp 都行。

  name: 晚霞                 # 显示的名字
  author: 谁做的
  font: journal              # 按键上的字，候选词不变。system、journal（手写）、serif（衬线）、rounded、"family:字体族"、"file:文件名"，见 list_fonts。用户自己选过字体时以用户的为准

  background:                # 背景图铺满整个键盘，多出来的裁掉，宽高比大约 1.45
    image: background.jpg
    imageDark: night.jpg     # 深色模式另用一张
    opacity: 1               # 图片的不透明度 0...1
    dim: 0.2                 # 盖一层黑（正数）或白（负数），-1...1

  colors:                    # 浅色模式，也是深色模式的默认
    background: "#D1D3D9"    # 没有背景图时的底色
    key: "#FFFFFFB3"         # 字母键
    keyPressed: "#FFFFFF"
    functionKey: "#FFFFFF73" # 换行、删除、上档这些
    functionKeyPressed: "#FFFFFFD9"
    text: "#000000"          # 键上的字
    textPressed: "#000000"
    functionText: "#000000"
    swipeText: "#00000099"   # 划动的小字
    border: "#00000022"
    shadow: "#00000000"
    plate: "#FFFFFFB3"       # 候选栏和工具栏的衬底
    toolbarIcon: "#333333"
    input: "#000000"         # 正在打的拼音
    candidate: "#000000"
    comment: "#666666"
    firstCandidate: "#FFFFFF"
    firstCandidateBackground: "#FF6B5E"
    bubble: "#FFFFFF"        # 按住字母时放大的气泡
    bubbleText: "#000000"
  dark:                      # 深色模式盖过上面的，项目一样
    key: "#00000080"
    text: "#FFFFFF"

  cornerRadius: 10           # 按键圆角
  borderWidth: 1
  keyImages:                 # 按键的底图，有图就盖住颜色
    key: key.png
    function: function.png
    space: space.png
    pressed: pressed.png     # 所有键按下时
    slice: 12                # 四边各留 12 点不拉伸，画边框、圆角用；不写就是铺满
  keys:                      # 单独改某个键，盖过上面所有的
    a: { image: cat.png, pressedImage: cat2.png, hidesText: true }
    space: { color: "#FF6B5E", pressedColor: "#D9534A", textColor: "#FFFFFF" }
    "，": { color: "#FFE08A" }
  # 键的名字：字母用小写，符号写它自己，功能键是 \(keyNames.joined(separator: "、"))，也可以写键上显示的字

  haptics:
    style: custom            # \(Haptics.styles.joined(separator: "、"))。apple 是苹果键盘的手感
    intensity: 0.7           # 强弱 0...1，apple 和 custom 有效
    sharpness: 0.4           # 沉闷到清脆 0...1，custom 有效
  sound: true                # 按键音

  # 下面几段格式和 get_keyboard_config 里的一样，工具栏高度、按键布局、划动都能跟着皮肤换。列表是整个替换
  style: { plateRadius: 10, toolbarIconSize: 15, candidateRadius: 8 }
  toolbar: { heightOfToolbar: 50, candidateWordFontSize: 20 }
  keyboard: { displayButtonBubbles: true }

  让字看得清：背景图花的时候，key 用六七成不透明的纯色，或者加 dim。改完用 preview_keyboard 看浅色和深色两张。
  键盘最下面放地球和话筒的一条由系统画，皮肤盖不到。

  """
}
