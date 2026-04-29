#!/usr/bin/env bash
# 测试 5c-3 步骤 3 中的 plist 解析（plutil + jq）

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$ROOT/scripts/lib/launchd-plist.sh"

FIX="$ROOT/tests/fixtures/launchd"

# 平台护栏：测试需要 plutil + jq
need_plutil() {
  command -v plutil >/dev/null 2>&1 || { echo "  ⊘ plutil 不可用，跳过"; return 0; }
  command -v jq >/dev/null 2>&1 || { echo "  ⊘ jq 不可用，跳过"; return 0; }
  return 1
}

it_extract_label_from_standard_plist() {
  need_plutil && return 0
  local label
  label=$(extract_plist_label "$FIX/standard-launch-agent.plist")
  assert_eq "com.example.standard.agent" "$label"
}

it_extract_program_args_from_standard_plist() {
  need_plutil && return 0
  local args
  args=$(extract_plist_program_args "$FIX/standard-launch-agent.plist")
  assert_contains "$args" "/usr/bin/python3"
  assert_contains "$args" "feishu-pushback.py"
}

it_extract_watch_paths_from_standard_plist() {
  need_plutil && return 0
  local watches
  watches=$(extract_plist_watch_paths "$FIX/standard-launch-agent.plist")
  assert_contains "$watches" "/tmp/example-watch"
}

it_extract_program_args_handles_missing_watchpaths() {
  need_plutil && return 0
  # 老式 plist 可能没有 WatchPaths 键 — 函数应优雅返回空数组而非报错
  local watches
  watches=$(extract_plist_watch_paths "$FIX/no-watch-paths.plist") || true
  assert_eq "" "$watches" "missing WatchPaths → empty"
}

it_extract_label_invalid_plist_returns_empty() {
  need_plutil && return 0
  # 不是有效 plist → 应返回空 + 非零 exit code
  local label
  label=$(extract_plist_label "$FIX/not-a-plist.txt" 2>/dev/null) || true
  assert_eq "" "$label" "invalid plist → empty label"
}

it_match_paths_hits_program_args() {
  need_plutil && return 0
  # target_paths 含 plist 引用的脚本绝对路径 → 应该命中
  local target_paths
  target_paths=$(printf '%s\n' "/usr/bin/python3" "/Users/me/.hermes/scripts/feishu-pushback.py")
  if plist_references_any_path "$FIX/standard-launch-agent.plist" "$target_paths"; then
    return 0
  else
    echo "  ❌ expected hit, got miss"
    return 1
  fi
}

it_match_paths_misses_when_unrelated() {
  need_plutil && return 0
  # target_paths 是 plist 完全未引用的路径 → 不应命中
  local target_paths
  target_paths=$(printf '%s\n' "/some/totally/unrelated/path.txt")
  if plist_references_any_path "$FIX/standard-launch-agent.plist" "$target_paths"; then
    echo "  ❌ expected miss, got hit"
    return 1
  fi
}

it_extract_label_from_system_plist() {
  need_plutil && return 0
  local label
  label=$(extract_plist_label "$FIX/system-launch-daemon.plist")
  assert_eq "com.example.system.daemon" "$label"
}
