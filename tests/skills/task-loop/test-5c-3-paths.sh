#!/usr/bin/env bash
# 测试 5c-3 步骤 2 中的路径归一化（4 形态）

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$ROOT/scripts/lib/launchd-paths.sh"

it_normalize_tilde_path() {
  local result
  result=$(normalize_path "~/foo.py")
  assert_contains "$result" "$HOME/foo.py" "abs form"
  assert_contains "$result" "~/foo.py" "tilde form"
  assert_contains "$result" "\$HOME/foo.py" "HOME form"
}

it_normalize_absolute_path() {
  local result
  result=$(normalize_path "$HOME/scripts/bar.sh")
  assert_contains "$result" "$HOME/scripts/bar.sh" "abs form preserved"
  assert_contains "$result" "~/scripts/bar.sh" "tilde reverse-construct"
  assert_contains "$result" "\$HOME/scripts/bar.sh" "HOME reverse-construct"
}

it_normalize_home_var_path() {
  local result
  result=$(normalize_path "\$HOME/configs/baz.conf")
  assert_contains "$result" "$HOME/configs/baz.conf" "abs form"
  assert_contains "$result" "~/configs/baz.conf" "tilde form"
  assert_contains "$result" "\$HOME/configs/baz.conf" "HOME form preserved"
}

it_normalize_unrelated_absolute_path() {
  local result
  result=$(normalize_path "/usr/local/bin/foo")
  # 绝对路径不在 $HOME 下时，仍只产出 abs+real 两种形态（home/tilde 没意义）
  assert_contains "$result" "/usr/local/bin/foo" "abs"
  # 不应当强行套出 ~/usr/local/... 这种荒谬形态
  if [[ "$result" == *"~/usr/local"* ]]; then
    echo "  ❌ unexpected tilde form for non-home path"
    return 1
  fi
}
