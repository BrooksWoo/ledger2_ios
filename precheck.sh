#!/usr/bin/env bash
# 拾光记账 iOS 推送前静态守门
# 作用：本机（无 Mac/Xcode 也能跑）扫描已知 iOS15+ API 误用与历史编译坑，
#       避免每轮都靠 Codemagic 编译报错才发现。
# 用法：bash precheck.sh
set -u
cd "$(dirname "$0")"

FAIL=0
WARN=0
SRC="ShiguangLedger"

hr() { echo "------------------------------------------------------------"; }

# 扫描函数：$1=模式 $2=说明 $3=级别(error|warn)
scan() {
  local pat="$1" desc="$2" lvl="${3:-error}"
  local hits
  hits=$(grep -rEn "$pat" "$SRC" --include='*.swift' 2>/dev/null || true)
  if [ -n "$hits" ]; then
    echo "[$lvl] $desc"
    echo "$hits" | sed 's/^/      /'
    if [ "$lvl" = "error" ]; then FAIL=$((FAIL+1)); else WARN=$((WARN+1)); fi
  fi
}

echo "==> 拾光记账 iOS 静态守门"
echo "==> 部署目标检查"
grep -n "IPHONEOS_DEPLOYMENT_TARGET" ShiguangLedger.xcodeproj/project.pbxproj | head -1
grep -n "xcode:" codemagic.yaml | head -1
hr

echo "==> [1] Swift 原生数值误用 NSNumber 成员（历史坑：int64Value/doubleValue）"
# Double/Int64 没有 .int64Value/.doubleValue；只有 NSNumber 有。
# 允许：as? NSNumber)?.int64Value / n.doubleValue (a as NSNumber)。其余均视为可疑。
scan '\([^)]*as\? Double\)\?\.int64Value' "error: Double.int64Value 非法" 
scan 'as\? Int64\)\?\.doubleValue' "error: Int64.doubleValue 非法"
scan 'UserDefaults[^\n]*\.int64\(' "error: UserDefaults.int64(forKey:) 不可用"
hr

echo "==> == iOS 15+ 专属 API（部署目标 14.0，误用会编译失败） =="
scan '\.task\s*\{' "iOS15+ .task"
scan '\.searchable' "iOS15+ .searchable"
scan '\.foregroundStyle' "iOS15+ .foregroundStyle"
scan '\.swipeActions' "iOS15+ .swipeActions"
scan '\.autocorrectionDisabled' "iOS15+ .autocorrectionDisabled"
scan '\.textInputAutocapitalization' "iOS15+ .textInputAutocapitalization"
scan 'NavigationStack' "iOS16+ NavigationStack"
scan '\.scrollContentBackground' "iOS16+ .scrollContentBackground"
scan 'ShareLink' "iOS16+ ShareLink"
scan 'AsyncImage' "iOS15+ AsyncImage"
# Button(role:) 只报 role 出现在 Button(...) 内，Label 无关
scan 'Button\([^)]*,\s*role\s*:' "iOS15+ Button(role:)"
hr

echo "==> [3] 部署目标与配置"
DEP=$(grep -o 'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*' ShiguangLedger.xcodeproj/project.pbxproj | sort -u)
echo "      部署目标: $DEP"
XC=$(grep -o 'xcode: [0-9.]*' codemagic.yaml | head -1)
echo "      Xcode:   $XC"
if echo "$DEP" | grep -qv '14.0'; then
  echo "[warn] 存在非 14.0 的部署目标，确认是否有意"; WARN=$((WARN+1))
fi
hr

echo "==> 结果: $FAIL 个 error, $WARN 个 warn"
if [ "$FAIL" -gt 0 ]; then
  echo "!! 静态守门未通过，请先修复上面的 error 再推送。" >&2
  exit 1
fi
echo "==> 静态守门通过（不代表编译一定成功，但已知坑已排除）"
exit 0
