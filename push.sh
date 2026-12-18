#!/usr/bin/env bash
# 拾光记账 iOS 仓库推送脚本
# 作用：绕开本机不稳定的代理 + HTTP/1.1 + 自动重试，解决 GitHub "Connection reset"
# 用法：bash push.sh [分支名]   例：bash push.sh main
set -u
cd "$(dirname "$0")"

# 本机环境变量里的代理 127.0.0.1:57558 时好时坏，直接清掉走直连
unset HTTPS_PROXY HTTP_PROXY https_proxy http_proxy ALL_PROXY all_proxy

BRANCH="${1:-main}"
echo "==> 目标分支: $BRANCH"
echo "==> 当前状态:"
git status -sb

for i in 1 2 3 4 5; do
  echo "==> 推送尝试 $i/5 ..."
  if GIT_TERMINAL_PROMPT=0 git -c http.version=HTTP/1.1 push origin "$BRANCH"; then
    echo "==> 推送成功"
    git status -sb
    exit 0
  fi
  echo "!! 第 $i 次失败，重试..."
done

echo "!! 连续 5 次失败。请检查：1) 网络 2) GitHub 令牌是否过期" >&2
exit 1
