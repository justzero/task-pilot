#!/usr/bin/env bash
# 测试 verification type 协议改造（任务 #36）
# 协议见 skills/task-loop/SKILL.md "5e_verification" 章节
#
# 这是协议级（Markdown）改造，无可执行代码可单测，因此采用结构化文档验证：
# 验证 SKILL.md 与配套文件中"必须存在的协议骨架"未被破坏，
# 防止后续编辑误删 verification 路径或 type 守卫。

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

TASK_LOOP="$ROOT/skills/task-loop/SKILL.md"
TASK_ADD="$ROOT/skills/task-add/SKILL.md"
TASK_PUBLISH="$ROOT/skills/task-publish/SKILL.md"
TASK_PILOT="$ROOT/skills/task-pilot/SKILL.md"
INSTALL_SH="$ROOT/install.sh"
README="$ROOT/README.md"
CLAUDE_MD="$ROOT/CLAUDE.md"
PERSONA_DOC="$ROOT/docs/persona-routing.md"

# ---- task-loop SKILL.md：核心协议 ----

it_task_loop_has_type_branch_at_5e_entry() {
  local content
  content=$(grep -A 14 '^#### 5e\. ' "$TASK_LOOP" | head -20)
  assert_contains "$content" "type 分支" "5e 入口必须有 type 分支说明"
  assert_contains "$content" "verification" "5e 入口必须列出 verification type"
  assert_contains "$content" "5e_verification" "5e 入口必须指向 5e_verification 章节"
}

it_task_loop_has_5e_verification_section() {
  if grep -q '^#### 5e_verification\.' "$TASK_LOOP"; then
    return 0
  fi
  echo "  ❌ task-loop SKILL.md 缺少 '#### 5e_verification.' 章节"
  return 1
}

it_5e_verification_appears_between_5e_and_5f() {
  local line_5e line_verif line_5f
  line_5e=$(grep -n '^#### 5e\. ' "$TASK_LOOP" | head -1 | cut -d: -f1)
  line_verif=$(grep -n '^#### 5e_verification\.' "$TASK_LOOP" | head -1 | cut -d: -f1)
  line_5f=$(grep -n '^#### 5f\. ' "$TASK_LOOP" | head -1 | cut -d: -f1)
  if [[ -z "$line_5e" || -z "$line_verif" || -z "$line_5f" ]]; then
    echo "  ❌ 章节锚点缺失: 5e=$line_5e verif=$line_verif 5f=$line_5f"
    return 1
  fi
  if (( line_5e < line_verif && line_verif < line_5f )); then
    return 0
  fi
  echo "  ❌ 章节顺序错误：要求 5e($line_5e) < 5e_verification($line_verif) < 5f($line_5f)"
  return 1
}

it_5e_verification_documents_skipped_phases() {
  local section
  section=$(awk '/^#### 5e_verification\./,/^#### 5f\. /' "$TASK_LOOP")
  assert_contains "$section" "5c 创建任务分支" "verification 必须显式列出"跳过 5c 分支""
  assert_contains "$section" "Phase 2 RED" "verification 必须显式列出"跳过 Phase 2 RED""
  assert_contains "$section" "Phase 3 GREEN" "verification 必须显式列出"跳过 Phase 3 GREEN""
  assert_contains "$section" "Phase 4.5" "verification 必须显式列出"跳过 Phase 4.5 三层验证""
  assert_contains "$section" "Phase 5 git commit" "verification 必须显式列出"跳过 Phase 5 commit""
}

it_5e_verification_keeps_retro_alive() {
  local section
  section=$(awk '/^#### 5e_verification\./,/^#### 5f\. /' "$TASK_LOOP")
  assert_contains "$section" "5f-2" "verification 必须保留 5f-2 强制复盘"
  assert_contains "$section" "保留" "verification 必须显式标记 5f-2 为"保留""
}

it_5e_verification_describes_phase_2_prime() {
  local section
  section=$(awk '/^#### 5e_verification\./,/^#### 5f\. /' "$TASK_LOOP")
  assert_contains "$section" "Phase 2′" "verification 必须有 Phase 2′ 执行验证步骤"
}

it_5g_has_verification_type_guard() {
  local section
  section=$(awk '/^#### 5g\. /,/^#### 5g-1b/' "$TASK_LOOP")
  assert_contains "$section" "type == \"verification\"" "5g 必须有 verification type 守卫"
  assert_contains "$section" "5e_verification" "5g 守卫必须指回 5e_verification"
}

it_5h_has_verification_type_guard() {
  local section
  section=$(awk '/^#### 5h\. /,/^#### 间隔策略/' "$TASK_LOOP")
  assert_contains "$section" "type == \"verification\"" "5h 必须有 verification type 守卫"
  assert_contains "$section" "派生 bug-fix" "5h 守卫必须说明"派生 bug-fix""
}

# ---- task-add / task-publish：UX 改造 ----

it_task_add_lists_verification_in_type_enum() {
  local content
  content=$(cat "$TASK_ADD")
  assert_contains "$content" "experiment / feature / bug-fix / self-iteration / verification" \
    "task-add type 枚举必须包含 verification"
}

it_task_add_has_verification_target_question() {
  local content
  content=$(cat "$TASK_ADD")
  assert_contains "$content" "要验证什么？" "task-add 必须有 verification 的目标确认问题"
}

it_task_publish_lists_verification_in_type_enum() {
  local content
  content=$(cat "$TASK_PUBLISH")
  assert_contains "$content" "experiment / feature / bug-fix / self-iteration / verification" \
    "task-publish type 枚举必须包含 verification"
}

it_task_publish_has_verification_target_question() {
  local content
  content=$(cat "$TASK_PUBLISH")
  assert_contains "$content" "要验证什么？" "task-publish 必须有 verification 的目标确认问题"
}

# ---- 配置文件：auto_execute 默认值 ----

it_install_sh_seeds_verification_auto_execute() {
  local content
  content=$(cat "$INSTALL_SH")
  assert_contains "$content" "verification: true" \
    "install.sh 模板 config 必须 auto_execute verification: true"
}

it_task_pilot_skill_seeds_verification_auto_execute() {
  local content
  content=$(cat "$TASK_PILOT")
  assert_contains "$content" "verification: true" \
    "task-pilot SKILL.md 配置示例必须 auto_execute verification: true"
}

it_readme_documents_verification_auto_execute() {
  local content
  content=$(cat "$README")
  assert_contains "$content" "verification: true" \
    "README config 示例必须含 verification: true"
}

# ---- 文档同步：README / CLAUDE.md / persona-routing ----

it_readme_lists_verification_in_type_table() {
  local content
  content=$(cat "$README")
  assert_contains "$content" '`verification`' "README 任务类型表必须列出 verification"
  assert_contains "$content" "轻量路径" "README 必须说明 verification 走轻量路径"
}

it_claude_md_lists_verification_in_type_table() {
  local content
  content=$(cat "$CLAUDE_MD")
  assert_contains "$content" "verification" "CLAUDE.md 任务类型表必须列出 verification"
  assert_contains "$content" "轻量" "CLAUDE.md 必须说明 verification 走轻量路径"
}

it_persona_doc_recommends_verification_reviewers() {
  local content
  content=$(cat "$PERSONA_DOC")
  assert_contains "$content" "| verification |" "persona-routing 必须有 verification 行"
  assert_contains "$content" "无 diff 可 review" "persona-routing 必须说明 verification reviewers 默认空"
}

it_persona_doc_recommends_verification_main_agent() {
  local content
  content=$(cat "$PERSONA_DOC")
  assert_contains "$content" "agency-testing-test-results-analyzer" \
    "persona-routing 必须把 test-results-analyzer 列为 verification 主推荐"
}

# ---- 不变量保护：verification 不能破坏现有 4 种 type ----

it_existing_types_still_present_in_task_loop() {
  local content
  content=$(cat "$TASK_LOOP")
  assert_contains "$content" "feature" "task-loop 必须保留 feature type"
  assert_contains "$content" "bug-fix" "task-loop 必须保留 bug-fix type"
  assert_contains "$content" "self-iteration" "task-loop 必须保留 self-iteration type"
  assert_contains "$content" "experiment" "task-loop 必须保留 experiment type"
}

it_5f_2_retro_section_still_present() {
  if grep -q '^#### 5f-2\.' "$TASK_LOOP"; then
    return 0
  fi
  echo "  ❌ 5f-2 强制复盘章节缺失（协议骨架）"
  return 1
}
