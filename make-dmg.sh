#!/bin/bash
# 生成 HolderGent 的拖拽安装 DMG。
#
#   ./make-dmg.sh            用现有 build/HolderGent.app 打包（不重新编译）
#   ./make-dmg.sh --build    先跑 ./build.sh 再打包
#
# 产物：build/HolderGent-<版本>.dmg
#
# 默认不编译：build.sh 会 rm -rf 整个 app，macOS 的安全删除机制会把旧 app
# 挪进废纸篓留残影；只打包时没必要动它。
set -euo pipefail
cd "$(dirname "$0")"

APP="build/HolderGent.app"
BIN="$APP/Contents/MacOS/HolderGent"

if [ "${1:-}" = "--build" ]; then
    ./build.sh
fi

if [ ! -x "$BIN" ]; then
    echo "✗ 缺少 $APP，先执行 ./build.sh（或 ./make-dmg.sh --build）"
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist")"
mkdir -p build

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/holdergent-dmg.XXXXXX")"
trap 'rm -rf "$STAGE" 2>/dev/null || true' EXIT

echo "==> 准备安装目录"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# 未做 Apple 公证，首次打开会被 Gatekeeper 拦，说明随包分发
cat > "$STAGE/安装说明.txt" <<EOF
HolderGent ${VERSION}（build ${BUILD}）

安装
1. 把 HolderGent.app 拖进 Applications 文件夹
2. 首次打开：在「应用程序」里右键 HolderGent.app → 打开 → 再点「打开」
   直接双击会被提示「无法验证开发者」，这是本包未做 Apple 公证的正常现象

如果右键「打开」仍然打不开，在终端执行一次：
   xattr -dr com.apple.quarantine /Applications/HolderGent.app

使用
- 每块屏幕左下角有一枚 L 形角标，点它（或鼠标滑入左下角触发角）拉出抽屉
- 默认快捷键 ⌥⌘↓ 直接呼出面板，不需要任何系统权限
- 抽屉里可拖入 App / 文件夹 / 文件，也可拖出到桌面或其他 App

权限
- 默认的「点击角标 / 快捷键」呼出不需要授权
- 只有在菜单里开启「滚轴中键呼出」时，才需要在
  「系统设置 → 隐私与安全性 → 辅助功能」里勾选 HolderGent，
  然后重新打开应用

卸载
- 菜单栏图标 → 退出，然后把 HolderGent.app 拖进废纸篓
- 若装过开机自启，执行：launchctl bootout gui/\$(id -u) ~/Library/LaunchAgents/com.wilkins.holdergent.plist
EOF

DMG="build/HolderGent-${VERSION}.dmg"
echo "==> 打包 DMG（${VERSION} / build ${BUILD}）"
rm -f "$DMG" 2>/dev/null || true
hdiutil create -volname "HolderGent" \
               -srcfolder "$STAGE" \
               -ov -format UDZO \
               "$DMG" >/dev/null

echo "==> 完成: $(pwd)/$DMG ($(du -h "$DMG" | awk '{print $1}'))"
