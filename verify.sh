#!/bin/bash
# HolderGent 回归验收：Store + 角标自检、金标画板比对、签名
#
#   ./verify.sh          用现有 build/HolderGent.app 验收
#   ./verify.sh --build  先 ./build.sh 再验收
#
# 自检与渲染都只走临时目录/离屏，不读写真实 store.json、不碰运行中实例。
# 退出码：0 全绿；1 有失败；2 构建或缺少二进制。
set -uo pipefail
cd "$(dirname "$0")"

BIN="build/HolderGent.app/Contents/MacOS/HolderGent"
GOLDEN="tests/golden/handle-sheet.png"
OUT="tests/out"
FAIL=0
mkdir -p "$OUT"

if [ "${1:-}" = "--build" ]; then
    echo "== 先构建 =="
    ./build.sh || exit 2
fi

if [ ! -x "$BIN" ]; then
    echo "缺少 $BIN，先运行 ./build.sh"
    exit 2
fi

echo "① 自检（Store 18 项 + 角标 8 项）"
SELF="$("$BIN" --selftest "$OUT/handle-sheet.png" 2>&1)"
RC=$?
echo "$SELF" | grep -c "✓" | sed 's/^/   通过项：/'
if [ "$RC" -ne 0 ] || echo "$SELF" | grep -q "✗"; then
    echo "$SELF" | grep "✗" | sed 's/^/   /'
    echo "   ✗ 自检存在失败项（exit=$RC）"
    FAIL=1
else
    echo "   PASS"
fi

echo "② 角标金标比对"
if cmp -s "$GOLDEN" "$OUT/handle-sheet.png"; then
    echo "   一致"
else
    echo "   ✗ 与金标不一致（新图: $OUT/handle-sheet.png）"
    FAIL=1
fi

echo "③ 签名"
if codesign --verify --strict build/HolderGent.app 2>/dev/null; then
    echo "   PASS"
else
    echo "   ✗ codesign 校验失败"
    FAIL=1
fi

echo
if [ "$FAIL" -eq 0 ]; then echo "== 全部通过 =="; else echo "== 存在失败项 =="; fi
exit "$FAIL"
