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

echo "============================================================"
echo "==> 本次构建的源码版本（贴日志时务必核对这一行）："
echo "==> commit: $(git rev-parse HEAD 2>/dev/null || echo 'unknown')"
echo "==> 提交说明: $(git log -1 --pretty=%s 2>/dev/null || echo 'unknown')"
echo "============================================================"

echo "==> 清理旧产物"
rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> 构建真机 arm64 版（关闭签名，暴露 Swift 编译错误）"
# 注意：用 -target 时不能配 -derivedDataPath（xcodebuild 要求它必须与 -scheme 同用），
# 改用 SYMROOT 指定产物目录，无需 shared scheme。
xcodebuild -project "$PROJECT" \
  -target "$TARGET" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  SYMROOT="$OUT/symroot" \
  build

echo "==> 定位 .app"
APP="$OUT/symroot/$CONFIG-iphoneos/$TARGET.app"
if [ ! -d "$APP" ]; then
  echo "!! 找不到构建产物 .app，构建失败"
  exit 1
fi

echo "==> 打包为 unsigned IPA"
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
cd "$OUT"
zip -qry "$IPA" Payload
cd "$PROJ_DIR"

echo "==> 完成：$IPA"
ls -lh "$IPA"
