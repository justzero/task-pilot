#!/bin/bash
# Task Pilot 安装脚本
# 将源码中的 skill 目录 symlink 到 ~/.claude/skills/
# 将 personas/*.md 人格文件 symlink 到 ~/.claude/agents/

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILLS_SRC="$SCRIPT_DIR/skills"
SKILLS_DST="$HOME/.claude/skills"
PERSONAS_SRC="$SCRIPT_DIR/personas"
PERSONAS_DST="$HOME/.claude/agents"
SCRIPTS_SRC="$SCRIPT_DIR/scripts"

echo "Task Pilot Installer"
echo "Skill 源码: $SKILLS_SRC"
echo "Skill 目标: $SKILLS_DST"
echo "Persona 源码: $PERSONAS_SRC"
echo "Persona 目标: $PERSONAS_DST"
echo "Scripts: $SCRIPTS_SRC"
echo ""

# 确保目标目录存在
mkdir -p "$SKILLS_DST"
mkdir -p "$PERSONAS_DST"
mkdir -p "$SCRIPTS_SRC"

# 给 scripts/*.sh 加可执行位（daemon 生命周期管理脚本）
if [ -d "$SCRIPTS_SRC" ]; then
    for s in "$SCRIPTS_SRC"/*.sh; do
        [ -f "$s" ] || continue
        if [ ! -x "$s" ]; then
            chmod +x "$s"
            echo "  +x: $(basename "$s")"
        fi
    done
fi

# 遍历所有 skill 目录
for skill_dir in "$SKILLS_SRC"/*/; do
    skill_name=$(basename "$skill_dir")
    src="$SKILLS_SRC/$skill_name"
    dst="$SKILLS_DST/$skill_name"

    # 如果目标已存在且不是 symlink，备份
    if [ -d "$dst" ] && [ ! -L "$dst" ]; then
        echo "  备份: $dst → ${dst}.bak"
        mv "$dst" "${dst}.bak"
    fi

    # 如果已是正确的 symlink，跳过
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
        echo "  跳过: $skill_name (已链接)"
        continue
    fi

    # 删除旧链接（如指向其他位置）
    [ -L "$dst" ] && rm "$dst"

    # 创建 symlink
    ln -sf "$src" "$dst"
    echo "  链接 skill: $skill_name → $src"
done

# 遍历所有 persona 文件（personas/*.md），symlink 到 ~/.claude/agents/
if [ -d "$PERSONAS_SRC" ]; then
    for persona_file in "$PERSONAS_SRC"/*.md; do
        [ -f "$persona_file" ] || continue
        persona_name=$(basename "$persona_file")
        src="$PERSONAS_SRC/$persona_name"
        dst="$PERSONAS_DST/$persona_name"

        # 已存在且不是 symlink → 备份用户本地副本
        if [ -f "$dst" ] && [ ! -L "$dst" ]; then
            echo "  备份: $dst → ${dst}.bak"
            mv "$dst" "${dst}.bak"
        fi

        # 已是正确 symlink → 跳过
        if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
            echo "  跳过: $persona_name (已链接)"
            continue
        fi

        # 删除指向其他位置的旧链接
        [ -L "$dst" ] && rm "$dst"

        ln -sf "$src" "$dst"
        echo "  链接 persona: $persona_name → $src"
    done
fi

# 给 scripts/*.sh 加可执行权限（daemon 生命周期脚本: wake/watchdog/kill）
SCRIPTS_DIR="$SCRIPT_DIR/scripts"
if [ -d "$SCRIPTS_DIR" ]; then
    sh_count=0
    for sh in "$SCRIPTS_DIR"/*.sh; do
        [ -f "$sh" ] || continue
        chmod +x "$sh"
        sh_count=$((sh_count + 1))
    done
    if [ "$sh_count" -gt 0 ]; then
        echo "  chmod +x: scripts/*.sh ($sh_count 个)"
    fi
fi

# 初始化 ~/.tasks/ (如不存在)
if [ ! -d "$HOME/.tasks" ]; then
    echo ""
    echo "初始化 ~/.tasks/ ..."
    mkdir -p "$HOME/.tasks/daily" "$HOME/.tasks/projects"
    cat > "$HOME/.tasks/config.yaml" << 'EOF'
version: 1
auto_execute_rules:
  bug-fix: true
  self-iteration: true
  verification: true
  feature: false
  experiment: false
daily:
  morning_hour: 9
  evening_hour: 21
next_id: 1
EOF
    echo "  ~/.tasks/ 已创建"
fi

# 检查 CLAUDE.md 是否已有 task-pilot 配置
CLAUDE_MD="$HOME/.claude/CLAUDE.md"
if [ -f "$CLAUDE_MD" ] && grep -q "# task-pilot" "$CLAUDE_MD"; then
    echo ""
    echo "CLAUDE.md 已包含 task-pilot 配置，跳过"
else
    echo ""
    echo "更新 CLAUDE.md ..."
    cat >> "$CLAUDE_MD" << 'EOF'

# task-pilot
- **task-pilot** — 任务调度安装与帮助。Trigger: `/task-pilot`
When the user types `/task-pilot`, invoke the Skill tool with `skill: "task-pilot"` before doing anything else.
- **task-register** — 注册当前项目到调度系统。Trigger: `/task-register`
When the user types `/task-register`, invoke the Skill tool with `skill: "task-register"` before doing anything else.
- **task-add** — 添加任务到当前项目。Trigger: `/task-add`
When the user types `/task-add`, invoke the Skill tool with `skill: "task-add"` before doing anything else.
- **task-publish** — 向指定项目发布任务。Trigger: `/task-publish`
When the user types `/task-publish`, invoke the Skill tool with `skill: "task-publish"` before doing anything else.
- **task-loop** — 启动任务消费循环。Trigger: `/task-loop`
When the user types `/task-loop`, invoke the Skill tool with `skill: "task-loop"` before doing anything else.
- **task-approve** — 审批待确认任务。Trigger: `/task-approve`
When the user types `/task-approve`, invoke the Skill tool with `skill: "task-approve"` before doing anything else.
- **task-unblock** — 回复阻塞任务的问题。Trigger: `/task-unblock`
When the user types `/task-unblock`, invoke the Skill tool with `skill: "task-unblock"` before doing anything else.
- **task-rollback** — 回滚任务。Trigger: `/task-rollback`
When the user types `/task-rollback`, invoke the Skill tool with `skill: "task-rollback"` before doing anything else.
- **task-redo** — 重做失败的任务。Trigger: `/task-redo`
When the user types `/task-redo`, invoke the Skill tool with `skill: "task-redo"` before doing anything else.
- **task-status** — 查看任务状态。Trigger: `/task-status`
When the user types `/task-status`, invoke the Skill tool with `skill: "task-status"` before doing anything else.
- **task-daily** — 生成日报。Trigger: `/task-daily`
When the user types `/task-daily`, invoke the Skill tool with `skill: "task-daily"` before doing anything else.
EOF
    echo "  CLAUDE.md 已更新"
fi

echo ""
SKILL_COUNT=$(ls -d "$SKILLS_SRC"/*/ 2>/dev/null | wc -l | tr -d ' ')
PERSONA_COUNT=0
if [ -d "$PERSONAS_SRC" ]; then
    PERSONA_COUNT=$(ls "$PERSONAS_SRC"/*.md 2>/dev/null | wc -l | tr -d ' ')
fi
echo "安装完成! 共链接 $SKILL_COUNT 个 skill / $PERSONA_COUNT 个 persona"
echo ""
echo "使用方式:"
echo "  /task-pilot     — 查看帮助"
echo "  /task-register  — 注册项目"
echo "  /task-add       — 添加任务"
echo "  /task-loop      — 启动自动执行"
