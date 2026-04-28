#!/bin/bash
# watchdog.sh — 定期扫描所有项目的 processor session，闲置则关停
# 用法: watchdog.sh
# 建议: 由 launchd / cron 每 5 分钟跑一次（默认不集成调度，由用户选择）
#
# 关停条件（同时满足）:
#   1. session 'tp-processor-<project>' 正在运行
#   2. project 的 queue/ 为空
#   3. project 的 active/ 为空
#   4. project 的 done/failed/ 最新文件 mtime > IDLE_THRESHOLD_MIN 分钟前
#      （如果都没有，参考 project.yaml 的 mtime）
#
# 日志: ~/.tasks/watchdog.log（rotate 由后续派生任务实现）

set -e

# 闲置阈值（分钟）— 决策 #3 默认 30 分钟
IDLE_THRESHOLD_MIN="${TP_IDLE_THRESHOLD_MIN:-30}"
LOG="$HOME/.tasks/watchdog.log"

log() {
    echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*" | tee -a "$LOG"
}

# 依赖检查
if ! command -v tmux >/dev/null 2>&1; then
    echo "错误: tmux 未安装" >&2
    exit 1
fi

if [ ! -d "$HOME/.tasks/projects" ]; then
    echo "$HOME/.tasks/projects 不存在，task-pilot 未初始化" >&2
    exit 0
fi

# 跨平台 stat -f vs stat -c（macOS 用 -f %m，Linux 用 -c %Y）
if stat -f %m "$HOME/.tasks/projects" >/dev/null 2>&1; then
    STAT_MTIME='stat -f %m'
else
    STAT_MTIME='stat -c %Y'
fi

now=$(date +%s)
killed=0
checked=0

shopt -s nullglob 2>/dev/null || true
for proj_dir in "$HOME"/.tasks/projects/*/; do
    PROJECT=$(basename "$proj_dir")
    SESSION="tp-processor-${PROJECT}"

    # 没运行的 session 跳过
    tmux has-session -t "$SESSION" 2>/dev/null || continue
    checked=$((checked + 1))

    # queue/active 非空 → 不关
    QUEUE_COUNT=$(find "$proj_dir/queue" -maxdepth 1 -name "*.md" -type f 2>/dev/null | wc -l | tr -d ' ')
    ACTIVE_COUNT=$(find "$proj_dir/active" -maxdepth 1 -name "*.md" -type f 2>/dev/null | wc -l | tr -d ' ')
    if [ "$QUEUE_COUNT" -gt 0 ] || [ "$ACTIVE_COUNT" -gt 0 ]; then
        log "${PROJECT}: queue=${QUEUE_COUNT} active=${ACTIVE_COUNT}, 有任务在跑，跳过"
        continue
    fi

    # 找 done/failed 中最新文件 mtime
    LAST=""
    for d in "$proj_dir/done" "$proj_dir/failed"; do
        [ -d "$d" ] || continue
        for f in "$d"/*.md; do
            [ -f "$f" ] || continue
            m=$($STAT_MTIME "$f" 2>/dev/null || echo "")
            [ -z "$m" ] && continue
            if [ -z "$LAST" ] || [ "$m" -gt "$LAST" ]; then
                LAST="$m"
            fi
        done
    done

    # 如果 done/failed 都没有 → 用 project.yaml mtime
    if [ -z "$LAST" ]; then
        LAST=$($STAT_MTIME "$proj_dir/project.yaml" 2>/dev/null || echo "$now")
    fi

    IDLE_MIN=$(( (now - LAST) / 60 ))

    if [ "$IDLE_MIN" -ge "$IDLE_THRESHOLD_MIN" ]; then
        tmux kill-session -t "$SESSION"
        log "${PROJECT}: 闲置 ${IDLE_MIN}min ≥ ${IDLE_THRESHOLD_MIN}min + queue/active 空 → 关闭 ${SESSION}"
        killed=$((killed + 1))
    else
        log "${PROJECT}: 闲置 ${IDLE_MIN}min < ${IDLE_THRESHOLD_MIN}min，保留 ${SESSION}"
    fi
done

if [ "$checked" -eq 0 ]; then
    log "无运行中的 tp-processor-* session"
fi
log "watchdog 完成: 检查 ${checked} 个 session，关闭 ${killed} 个"
