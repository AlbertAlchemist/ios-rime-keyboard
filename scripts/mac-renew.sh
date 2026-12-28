#!/bin/zsh
# 免费 Apple ID 签的 App 只有 7 天有效。这个脚本用 Xcode 重新签名并装回手机（插线或同一 Wi-Fi 都行）。
# 由定时任务每半小时叫一次：没到时候、手机不在身边就直接退出。加 --now 立即续签。
#
# 需要 $HOME/Library/Application Support/MyKeyboard/ 里有：
#   config               TEAM=团队号  DEVICE=手机标识（可以有第三行 SUFFIX，默认 .团队号）
#   src/                 本仓库的一份独立克隆，和平时开发的目录分开
#   dictionary.zip       可选，自己的词库包，代替自带的 wanxiang-mini.zip
# 前提：Xcode → 设置 → Accounts 里登录了对应的 Apple ID。
D="$HOME/Library/Application Support/MyKeyboard"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
source "$D/config" || exit 1
SUFFIX=${SUFFIX-.$TEAM}
LOG="$D/renew.log"; now=$(date +%s)
last=$(cat "$D/last-success" 2>/dev/null || echo 0); age=$(( (now - last) / 86400 ))

# 远程登录时钥匙串是锁着的，不能直接签名；放一个 now 文件再叫醒定时任务，效果等于 --now
[[ -e "$D/now" ]] && { rm -f "$D/now"; set -- --now; }

say() { print -r -- "$(date '+%m-%d %H:%M') $*" | tee -a "$LOG"; }
fail() {
  say "失败：$*"
  # 还剩一两天才提醒，免得手机偶尔不在家也打扰
  (( age >= 5 )) && osascript -e 'display notification "自用键盘快到期了，自动续签没成功，请看 renew.log" with title "自用键盘"'
  exit 1
}

if [[ "$1" != --now ]]; then
  hour=$(date +%-H)
  (( age < 3 )) && exit 0                       # 刚续过
  (( age == 3 && (hour < 2 || hour > 6) )) && exit 0   # 第 3 天只在半夜试，第 4 天起随时试
fi

# 同一时间只跑一个；超过一小时的锁当作上次意外中断
[[ -d "$D/lock" ]] && (( now - $(stat -f %m "$D/lock") > 3600 )) && rmdir "$D/lock"
mkdir "$D/lock" 2>/dev/null || exit 0
trap 'rmdir "$D/lock" 2>/dev/null' EXIT

xcrun devicectl --timeout 40 device info details --device "$DEVICE" >/dev/null 2>&1 || { [[ "$1" == --now || $age -ge 5 ]] && fail "连不上手机"; exit 0; }

cd "$D/src" || fail "没有源码目录"
[[ -f Resources/SharedSupport/SharedSupport.zip ]] || make schema > "$D/schema.log" 2>&1 || fail "准备基础词库出错，见 schema.log"
[[ -f "$D/dictionary.zip" ]] && cp "$D/dictionary.zip" Resources/SharedSupport/wanxiang-mini.zip

# 把本机缓存的旧描述文件挪走（不删），Xcode 才会去要一份新的 7 天
mkdir -p "$D/old-profiles"
for p in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision(N); do
  grep -qaF "mykeys.app$SUFFIX" "$p" && mv -f "$p" "$D/old-profiles/"
done

say "开始编译和签名"
xcodebuild build -project Hamster.xcodeproj -scheme Hamster -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$D/dd" -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" ID_SUFFIX="$SUFFIX" > "$D/build.log" 2>&1 \
  || fail "$(grep -E 'error:' "$D/build.log" | sort -u | head -3)"

APP="$D/dd/Build/Products/Release-iphoneos/Hamster.app"
for f in "$APP" "$APP"/PlugIns/*.appex; do
  until_=$(security cms -D -i "$f/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - -)
  left=$(( ($(date -j -u -f %Y-%m-%dT%H:%M:%SZ "$until_" +%s 2>/dev/null || echo 0) - now) / 3600 ))
  (( left >= 120 )) || fail "$(basename "$f") 的新签名只剩 $left 小时"
done

xcrun devicectl --timeout 600 device install app --device "$DEVICE" "$APP" > "$D/install.log" 2>&1 || fail "安装出错：$(grep -iE 'error' "$D/install.log" | head -2)"
print "$now" > "$D/last-success"
say "续签成功，有效到 $until_"
