#!/bin/zsh
# 把 build/HolderGent.app 装到 /Applications，并配置开机自启（LaunchAgent）
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="HolderGent.app"
SRC="build/$APP_NAME"
DEST="/Applications/$APP_NAME"
LABEL="com.wilkins.holdergent"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BIN="$DEST/Contents/MacOS/HolderGent"
DOMAIN="gui/$(id -u)"
LOG="$HOME/Library/Logs/HolderGent.log"

AUTOSTART=1
for arg in "$@"; do
  case "$arg" in
    --no-autostart) AUTOSTART=0 ;;
    -h|--help)
      echo "用法: ./install.sh [--no-autostart]"
      exit 0
      ;;
  esac
done

if [ ! -x "$SRC/Contents/MacOS/HolderGent" ]; then
  echo "还没编译，先执行 ./build.sh"
  exit 1
fi

echo "==> 停止正在运行的实例"
pkill -x HolderGent >/dev/null 2>&1 || true
rm -f /tmp/com.wilkins.holdergent.lock
launchctl bootout "$DOMAIN" "$PLIST" >/dev/null 2>&1 || true

echo "==> 拷贝到 /Applications"
# 先把旧版 mv 走再拷：直接覆盖会触发「删除文件」确认弹窗，mv 只是改名
OLD="$(mktemp -d "${TMPDIR:-/tmp}/holdergent-old.XXXXXX")"
if [ -d "$DEST" ]; then
  mv "$DEST" "$OLD/old.app" 2>/dev/null || true
fi
ditto "$SRC" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
rm -rf "$OLD" 2>/dev/null || true

AUTHORITY="$(codesign -dv --verbose=4 "$DEST" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
if [ -z "$AUTHORITY" ]; then
  echo "⚠️  当前是 ad-hoc 签名：重装后若系统曾弹过权限询问，可能需要重新勾选"
fi

if [ "$AUTOSTART" = "1" ]; then
  echo "==> 配置开机自启"
  mkdir -p "$(dirname "$PLIST")" "$HOME/Library/Logs"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$BIN</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>StandardOutPath</key>
    <string>$LOG</string>
    <key>StandardErrorPath</key>
    <string>$LOG</string>
</dict>
</plist>
EOF
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "已启用开机自启：$PLIST"
else
  echo "==> 启动（不自启）"
  launchctl submit -l "$LABEL" -- "$BIN" >/dev/null 2>&1 || open "$DEST"
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/Contents/Info.plist" 2>/dev/null || echo '?')"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$DEST/Contents/Info.plist" 2>/dev/null || echo '?')"
echo
echo "已安装：$DEST（版本 $VERSION / build $BUILD）"
echo "菜单栏应出现 HolderGent 图标，⌥⌘↓ 呼出面板。"
echo "关闭自启：launchctl bootout $DOMAIN $PLIST && rm $PLIST"
