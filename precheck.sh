#!/usr/bin/env bash
# 拾光记账 iOS 推送前静态守门（薄封装，实际逻辑在 precheck.py）
# 用法：bash precheck.sh   或   python precheck.py
cd "$(dirname "$0")"
if command -v python >/dev/null 2>&1; then
  exec python precheck.py
elif command -v python3 >/dev/null 2>&1; then
  exec python3 precheck.py
else
  echo "!! 本机没有 python，无法运行静态守门" >&2
  exit 2
fi
