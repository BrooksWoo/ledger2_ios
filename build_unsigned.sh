#!/usr/bin/env bash
# 云端 Mac（Codemagic / GitHub Actions）构建「未签名 IPA」脚本
# 用途：零第三方依赖的 ShiguangLedger.xcodeproj 直接出 .app -> Payload -> unsigned .ipa
# 签名留到 Windows 本机用 Sideloadly / 爱思助手 + 免费 Apple ID 完成，因此这里彻底关闭签名。
set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJ_DIR"

PROJECT="ShiguangLedger.xcodeproj"
TARGET="ShiguangLedger"
CONFIG="Release"
OUT="$PROJ_DIR/build"
ARCHIVE="$OUT/$TARGET.xcarchive"
APP="$ARCHIVE/Products/Applications/$TARGET.app"
IPA="$OUT/${TARGET}_unsigned.ipa"

echo "==> 清理旧产物"
rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> 构建 Simulator 通用版做快速自检（可选，失败即暴露 Swift 编译错误）"
# 仅编译检查，不签名；用 generic iOS 设备目标保证真机架构 arm64
xcodebuild -project "$PROJECT" \
  -target "$TARGET" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  -derivedDataPath "$OUT/derivedData" \
  build

echo "==> 定位 .app"
if [ ! -d "$OUT/derivedData/Build/Products/$CONFIG-iphoneos/$TARGET.app" ]; then
  echo "!! 找不到构建产物 .app，构建失败"
  exit 1
fi
APP="$OUT/derivedData/Build/Products/$CONFIG-iphoneos/$TARGET.app"

echo "==> 打包为 unsigned IPA"
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
cd "$OUT"
zip -qry "$IPA" Payload
cd "$PROJ_DIR"

echo "==> 完成：$IPA"
ls -lh "$IPA"
