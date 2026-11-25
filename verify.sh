#!/bin/bash
# HolderGent 回归验收：Store 自检 + 构建产物签名
#
#   ./verify.sh          用现有 build/HolderGent.app 验收
#   ./verify.sh --build  先 ./build.sh 再验收
#
# 自检只走临时目录（--selftest），不会读写真实 store.json。
# 退出码：0 全绿；1 有失败；2 构建或缺少二进制。
set -uo pipefail
cd "$(dirname "$0")"

BIN="build/HolderGent.app/Contents/MacOS/HolderGent"
FAIL=0

if [ "${1:-}" = "--build" ]; then
    echo "== 先构建 =="
    ./build.sh || exit 2
fi

if [ ! -x "$BIN" ]; then
    echo "缺少 $BIN，先运行 ./build.sh"
    exit 2
fi

echo "① Store 自检（--selftest，临时目录）"
OUT="$("$BIN" --selftest 2>&1)"
RC=$?
echo "$OUT" | grep -c "✓" | sed 's/^/   通过项：/'
if [ "$RC" -ne 0 ] || echo "$OUT" | grep -q "✗"; then
    echo "$OUT" | grep "✗" | sed 's/^/   /'
    echo "   ✗ 自检存在失败项（exit=$RC）"
    FAIL=1
else
    echo "   PASS"
fi

echo "② 签名"
if codesign --verify --strict build/HolderGent.app 2>/dev/null; then
    echo "   PASS"
else
    echo "   ✗ codesign 校验失败"
    FAIL=1
fi

echo
if [ "$FAIL" -eq 0 ]; then echo "== 全部通过 =="; else echo "== 存在失败项 =="; fi
exit "$FAIL"
