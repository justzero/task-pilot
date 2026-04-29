#!/usr/bin/env bash
# 测试 5c-3 步骤 3 中的 domain 推断逻辑
# 协议见 skills/task-loop/SKILL.md "domain 推断" 表

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$ROOT/scripts/lib/launchd-domain.sh"

UID_NUM="$(id -u)"

it_domain_user_launch_agent() {
  local result
  result=$(infer_domain "$HOME/Library/LaunchAgents/com.example.foo.plist")
  assert_eq "gui/$UID_NUM" "$result" "user-level LaunchAgent"
}

it_domain_user_launch_daemon() {
  local result
  result=$(infer_domain "$HOME/Library/LaunchDaemons/com.example.bar.plist")
  assert_eq "gui/$UID_NUM" "$result" "user-level LaunchDaemon (rare but valid)"
}

it_domain_system_launch_agent() {
  local result
  result=$(infer_domain "/Library/LaunchAgents/com.example.baz.plist")
  assert_eq "gui/$UID_NUM" "$result" "system-level LaunchAgent (still gui scope)"
}

it_domain_system_launch_daemon_skipped() {
  local result
  result=$(infer_domain "/Library/LaunchDaemons/com.example.qux.plist")
  assert_eq "skip" "$result" "system-level LaunchDaemon → skip (needs sudo)"
}

it_domain_unknown_path_skipped() {
  local result
  result=$(infer_domain "/some/random/path.plist")
  assert_eq "skip" "$result" "non-launchd path → skip"
}
