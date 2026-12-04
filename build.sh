#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")"

APP="build/HolderGent.app"
BIN="$APP/Contents/MacOS/HolderGent"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

clang -fobjc-arc -fmodules -O2 \
  -mmacosx-version-min=13.0 \
  -framework Cocoa -framework Carbon -framework ApplicationServices -framework QuartzCore -framework QuickLookUI \
  Sources/*.m \
  -o "$BIN"

cp Info.plist "$APP/Contents/Info.plist"

# 图标：tools/make_icon.py 生成，缺失时跳过（不阻断构建）
if [ -f assets/HolderGent.icns ]; then
  cp assets/HolderGent.icns "$APP/Contents/Resources/HolderGent.icns"
fi

codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || true

echo "built: $APP"
