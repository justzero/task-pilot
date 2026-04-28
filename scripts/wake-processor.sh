#!/bin/bash
# wake-processor.sh — 幂等唤醒指定项目的 task-pilot processor
# 用法: wake-processor.sh <project-name>
#       wake-processor.sh task-pilot
#
# 行为:
#   - 已存在 tmux session 'tp-processor-<project>' → 跳过（幂等）
#   - 否则: 起 tmux session + 进入项目目录 + 启动 claude + 发送 /task-loop
#   - caffeinate -is: 系统活跃时阻止睡眠（不强行常醒，省电）
#
# 依赖: tmux, claude (CLI), python3 (用于读取 project.yaml)

set -e

PROJECT="${1:-}"
if [ -z "$PROJECT" ]; then
    echo "用法: $0 <project-name>" >&2
    exit 1
fi

# 依赖检查
if ! command -v tmux >/dev/null 2>&1; then
    echo "错误: tmux 未安装。请先 'brew install tmux'。" >&2
    exit 1
fi
if ! command -v claude >/dev/null 2>&1; then
    echo "错误: claude CLI 未在 PATH 中。请确保 Claude Code 已安装。" >&2
    exit 1
fi

PROJECT_YAML="$HOME/.tasks/projects/$PROJECT/project.yaml"
if [ ! -f "$PROJECT_YAML" ]; then
    echo "错误: 项目 '$PROJECT' 未注册 ($PROJECT_YAML 不存在)" >&2
    echo "请先在项目目录跑 /task-register" >&2
    exit 1
fi

# 用 python3 读 project.yaml 的 path 字段（yq 不一定装）
PROJECT_PATH=$(python3 -c "
import sys, re
with open('$PROJECT_YAML') as f:
    for line in f:
        m = re.match(r'^path:\s*(.+?)\s*\$', line)
        if m:
            v = m.group(1).strip().strip('\"').strip(\"'\")
            print(v)
            sys.exit(0)
sys.exit(1)
" 2>/dev/null)

if [ -z "$PROJECT_PATH" ] || [ ! -d "$PROJECT_PATH" ]; then
    echo "错误: 无法从 $PROJECT_YAML 解析 path 字段，或路径不存在" >&2
    exit 1
fi

SESSION="tp-processor-${PROJECT}"

# 幂等: 已运行 → 跳过
if tmux has-session -t "$SESSION" 2>/dev/null; then
    echo "session $SESSION 已运行，跳过"
    exit 0
fi

# 起 session: caffeinate -is 包裹 → 系统活跃时不睡，闲时不耗电
tmux new -d -s "$SESSION" "caffeinate -is bash -c 'cd $PROJECT_PATH && claude'"

# 等 claude 启动（实测 3s 够；机器慢可调）
sleep 3

# 发 /task-loop 触发循环
tmux send-keys -t "$SESSION" "/task-loop" Enter

echo "session $SESSION 已唤起 ($PROJECT_PATH)"
