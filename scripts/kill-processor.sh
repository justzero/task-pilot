#!/bin/bash
# kill-processor.sh — 主人手动关闭 processor session
# 用法:
#   kill-processor.sh                  # 关所有 tp-processor-* session
#   kill-processor.sh <project-name>   # 只关指定项目的 session
#
# 与 watchdog.sh 的区别:
#   - watchdog 自动判断闲置后关停
#   - 本脚本是主人显式触发，无条件关停（不检查 queue/active 状态）

set -e

if ! command -v tmux >/dev/null 2>&1; then
    echo "错误: tmux 未安装" >&2
    exit 1
fi

PROJECT="$1"

if [ -z "$PROJECT" ]; then
    # 关所有 tp-processor-* session
    SESSIONS=$(tmux list-sessions -F '#S' 2>/dev/null | grep '^tp-processor-' || true)
    if [ -z "$SESSIONS" ]; then
        echo "没有运行中的 tp-processor-* session"
        exit 0
    fi
    while IFS= read -r s; do
        tmux kill-session -t "$s"
        echo "已关闭 $s"
    done <<< "$SESSIONS"
else
    # 只关指定项目
    SESSION="tp-processor-$PROJECT"
    if tmux has-session -t "$SESSION" 2>/dev/null; then
        tmux kill-session -t "$SESSION"
        echo "已关闭 $SESSION"
    else
        echo "$SESSION 未运行"
        exit 0
    fi
fi
