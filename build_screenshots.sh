#!/usr/bin/env bash
# 云端 Mac 上跑 iOS 模拟器，自动登录拉真实数据后截图，产出界面预览 PNG。
# 无需任何 iOS 设备。触发方式：在 Codemagic 手动跑 ios-screenshots 工作流。
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJ_DIR"

PROJECT="ShiguangLedger.xcodeproj"
TARGET="ShiguangLedger"
BUNDLE="com.shiguang.ledger.ios"
OUT="$PROJ_DIR/build_shots"
SYM="$OUT/symroot"
DEVICE="iPhone 16"

# CI 截图用的登录凭据（可通过 Codemagic 环境变量覆盖，避免明文进仓库）
USER="${CI_SYNC_USER:-shiguang}"
PWD="${CI_SYNC_PWD:-[REDACTED-PASSWORD]}"

echo "============================================================"
echo "==> 界面截图构建 commit: $(git rev-parse HEAD 2>/dev/null || echo unknown)"
echo "============================================================"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> 编译模拟器版（iphonesimulator SDK）"
xcodebuild -project "$PROJECT" \
  -target "$TARGET" \
  -configuration Debug \
  -sdk iphonesimulator \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  SYMROOT="$SYM" \
  build

APP="$SYM/Debug-iphonesimulator/$TARGET.app"
if [ ! -d "$APP" ]; then
  echo "!! 找不到模拟器产物 .app"; exit 1
fi

echo "==> 准备模拟器：$DEVICE"
# 若无该型号则退而求其次，取任意一个可用的 iPhone
if ! xcrun simctl list devices available | grep -q "$DEVICE"; then
  NEWDEV=$(xcrun simctl list devices available | grep -oE 'iPhone [^ (]+' | head -1)
  echo "    未找到 $DEVICE，改用 $NEWDEV"
  DEVICE="$NEWDEV"
fi
if ! xcrun simctl list devices | grep "$DEVICE" | grep -q Booted; then
  xcrun simctl boot "$DEVICE" 2>/dev/null || true
fi
xcrun simctl bootstatus "$DEVICE" -b

echo "==> 安装 App"
xcrun simctl install booted "$APP"

shoot() {
  local page="$1" name="$2"
  echo "==> 启动 App（page=$page）并等待同步..."
  xcrun simctl terminate booted "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch booted "$BUNDLE" \
    -ciSnapshot -ciUser "$USER" -ciPwd "$PWD" -ciPage "$page"
  # 等登录+云端同步+UI渲染完成
  sleep 18
  xcrun simctl io booted screenshot "$OUT/$name.png"
  echo "    已截 $name.png"
}

shoot 0 "01_时光页"
shoot 1 "02_统计页"

echo "==> 截图完成"
ls -lh "$OUT"/*.png
