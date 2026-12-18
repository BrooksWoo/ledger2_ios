#!/usr/bin/env python3
# 拾光记账 iOS 推送前静态守门（Python 版，Windows/Mac 都能跑）
# 作用：在没有 Mac/Xcode 的机器上，扫描已知编译坑与 iOS15+ API 误用，
#       避免每轮都靠 Codemagic 编译报错才发现。
# 用法：python precheck.py
import os, re, glob, sys

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "ShiguangLedger")
files = glob.glob(os.path.join(SRC, "*.swift"))
if not files:
    print("!! 找不到 Swift 源文件，检查路径:", SRC); sys.exit(2)

errors = []
warns = []

def add_error(msg): errors.append(msg)
def add_warn(msg): warns.append(msg)

# ---------- 已知编译坑（历史踩过的，逐条防回归） ----------

# 1) Swift 原生数值误用 NSNumber 成员（Double/Int64 没有 .int64Value/.doubleValue）
pat_nsnum = re.compile(r'(as\?\s*(?:Double|Int64|Int|Float))\s*\)?\s*\?*\.\s*(?:int64Value|doubleValue|floatValue)')
# 2) UserDefaults.int64(forKey:) 不可用
pat_ud_int64 = re.compile(r'UserDefaults[^\n]*\.int64\s*\(')
# 3) 自赋值 x = x（排除 self.x = x）
pat_self_assign = re.compile(r'(?<![.\w])([A-Za-z_]\w*)\s*=\s*\1\s*$')
# 4) if let 绑定非 Optional 数值构造（Double(..)/255 这类恒非Optional）
pat_nonopt_bind = re.compile(r'if\s+let\s+\w+\s*=\s*(?:Double|Int|Float)\([^)]*\)\s*[/+*\-]')
# 6) 赋值号空格不一致（Swift 要求 = 两侧空格一致，"x= y" 会编译失败）
pat_bad_space = re.compile(r'[A-Za-z_]\w*(?:=)(?=\s)', re.UNICODE)
# 7) Color(hex:) 参数必须是 0x 字面量或 UInt32(...)，Int 变量/下标需先转 UInt32
pat_hexcall = re.compile(r'Color\(hex:\s*([^)]+)\)')
# 8) SwiftUI frame 有两个不兼容重载：frame(width:height:alignment:) 与
#    frame(minWidth:idealWidth:maxWidth:minHeight:idealHeight:maxHeight:alignment:)
#    同一调用里混用 width/height 与 max*/min*/ideal* 会报 "extra argument 'width' in call"
pat_frame_mix = re.compile(r'\.frame\([^)]*\b(?:width|height)\s*:')
pat_frame_max = re.compile(r'\.frame\([^)]*\b(?:minWidth|maxWidth|minHeight|maxHeight|idealWidth|idealHeight)\s*:')
# 5) 未定义的 C 宏（SQLite3 的 TRANSIENT/STATIC 不随 module 导入）
sqlite_enums = {"SQLITE_OK","SQLITE_ROW","SQLITE_DONE","SQLITE_TEXT","SQLITE_INTEGER","SQLITE_FLOAT","SQLITE_NULL","SQLITE_BLOB"}
pat_macro = re.compile(r'\b(SQLITE_[A-Z_]+)\b')
all_text = "\n".join(open(f, encoding="utf-8").read() for f in files)
# 收集显式标注为 [UInt32] 的数组变量（其下标访问可作为 Color(hex:) 参数）
uint32_arrays = set(re.findall(r'\b(?:let|var)\s+(\w+)\s*:\s*\[UInt32\]', all_text))
used_macros = set()
for f in files:
    for m in pat_macro.finditer(open(f, encoding="utf-8").read()):
        used_macros.add(m.group(1))
for mac in sorted(used_macros):
    if mac in sqlite_enums: continue
    if not re.search(r'\b(?:let|var|typealias)\s+'+re.escape(mac)+r'\b', all_text):
        add_error(f"未定义的 C 宏 {mac}（Swift 不导入 C 宏，需 let 手动定义）")

for f in files:
    base = os.path.basename(f)
    for i, line in enumerate(open(f, encoding="utf-8"), 1):
        code = line.split("//")[0].rstrip()
        if pat_nsnum.search(code):
            add_error(f"{base}:{i} Swift 原生数值误用 NSNumber 成员: {code}")
        if pat_ud_int64.search(code):
            add_error(f"{base}:{i} UserDefaults.int64(forKey:) 不可用: {code}")
        if pat_self_assign.search(code):
            add_error(f"{base}:{i} 自赋值 x = x: {code}")
        if pat_nonopt_bind.search(code):
            add_error(f"{base}:{i} if let 绑定非 Optional 数值: {code}")
        # 赋值号空格：标识符紧贴 '=' 且 '=' 右侧有空格（排除 == >= <= != += 等）
        for m in re.finditer(r'(?<![=!<>+\-*/])([A-Za-z_]\w*)(=)(\s)', code):
            left = code[:m.start(2)]
            rhs = code[m.end(2):m.end(2)+1]
            if left and not left[-1].isspace() and rhs.isspace():
                add_error(f"{base}:{i} 赋值号空格不一致: {code}")
        # frame 参数混用（同一调用里 width/height + max*/min*/ideal*）
        for m in re.finditer(r'\.frame\([^)]*\)', code):
            seg = m.group(0)
            if pat_frame_mix.search(seg) and pat_frame_max.search(seg):
                add_error(f"{base}:{i} SwiftUI frame 参数混用（width/height 与 max*/min*/ideal* 不能同一调用）: {seg}")
        # Color(hex:) 参数类型
        for m in pat_hexcall.finditer(code):
            arg = m.group(1).strip()
            # 合法：0x 字面量、UInt32(...)、声明为 [UInt32] 数组的下标访问
            arr_idx = re.match(r'(\w+)\s*\[', arg)
            ok = (arg.startswith('0x') or arg.startswith('UInt32(')
                  or (arr_idx and arr_idx.group(1) in uint32_arrays))
            if not ok:
                add_error(f"{base}:{i} Color(hex:) 参数非 UInt32（Int 下标/变量需 UInt32(...) 转换或数组标注 [UInt32]）: {code}")

# ---------- iOS 15+ 专属 API（部署目标 14.0） ----------
ios15 = {
    r'\.task\s*\{': '.task',
    r'\.searchable': '.searchable',
    r'\.foregroundStyle': '.foregroundStyle',
    r'\.swipeActions': '.swipeActions',
    r'\.autocorrectionDisabled': '.autocorrectionDisabled',
    r'\.textInputAutocapitalization': '.textInputAutocapitalization',
    r'NavigationStack': 'NavigationStack(iOS16+)',
    r'\.scrollContentBackground': '.scrollContentBackground(iOS16+)',
    r'ShareLink': 'ShareLink(iOS16+)',
    r'AsyncImage': 'AsyncImage',
    r'Button\([^)]*,\s*role\s*:': 'Button(role:)',
}
for pat, label in ios15.items():
    for f in files:
        for i, line in enumerate(open(f, encoding="utf-8"), 1):
            if re.search(pat, line):
                add_error(f"{os.path.basename(f)}:{i} iOS15+ API: {label}: {line.rstrip()}")

# ---------- warning：Any? 隐式塞进 Any 字典 ----------
pat_any_coerce = re.compile(r'\?\s*\?\s*NSNull\(\)\).*as\s+Any')
for f in files:
    for i, line in enumerate(open(f, encoding="utf-8"), 1):
        if pat_any_coerce.search(line):
            add_warn(f"{os.path.basename(f)}:{i} Any? 塞进 Any 字典会告警: {line.rstrip()}")

# ---------- 配置检查 ----------
pbx = os.path.join(ROOT, "ShiguangLedger.xcodeproj", "project.pbxproj")
if os.path.exists(pbx):
    txt = open(pbx, encoding="utf-8").read()
    deploys = sorted(set(re.findall(r'IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([0-9.]+)', txt)))
    print("部署目标:", ", ".join(deploys))
    for d in deploys:
        if d != "14.0":
            add_warn(f"Xcode 部署目标为 {d}，非 14.0，确认是否有意")
cm = os.path.join(ROOT, "codemagic.yaml")
if os.path.exists(cm):
    xc = re.search(r'xcode:\s*([0-9.]+|latest)', open(cm, encoding="utf-8").read())
    print("Xcode:", xc.group(1) if xc else "未指定")
    if xc and xc.group(1) == "latest":
        add_warn("codemagic xcode=latest 会拉到不支持 iOS14 的新版，应钉 16.4")

# ---------- 输出 ----------
print("-" * 60)
for w in warns:
    print("[warn]", w)
for e in errors:
    print("[ERROR]", e)
print("-" * 60)
print(f"结果: {len(errors)} error, {len(warns)} warn")
if errors:
    print("!! 静态守门未通过，先修复上面的 error 再推送。")
    sys.exit(1)
print("==> 静态守门通过（不代表编译一定成功，但已知坑已排除）")
