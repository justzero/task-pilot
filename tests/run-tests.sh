#!/usr/bin/env bash
# tests/run-tests.sh — minimal pure-bash test harness for task-pilot
#
# 设计目标（task-pilot 零依赖原则）：
#   - 不引入 bats-core / shellspec 等外部测试框架（CLAUDE.md 写明"纯 Markdown + YAML，零外部依赖"）
#   - 测试用例就是普通 bash 脚本，文件名以 test-*.sh 命名
#   - 每个 .sh 文件可定义任意数量的 it_xxx 函数；run-tests.sh 自动收集并跑
#   - assert 函数最小集：assert_eq / assert_contains / assert_exit
#   - 失败时打印行号 + 期望/实际，整体 exit code 反映通过/失败
#
# 用法：
#   tests/run-tests.sh                          # 跑所有 tests/**/test-*.sh
#   tests/run-tests.sh tests/skills/task-loop   # 跑指定目录下的测试
#
# CI 友好：exit 0 仅当全部通过；任一失败 exit 1。

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="${1:-$ROOT/tests}"

PASS=0
FAIL=0
FAIL_DETAILS=()

# ---- assert 函数集 ----

# assert_eq <expected> <actual> [<message>]
assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="${3:-}"
  if [[ "$expected" == "$actual" ]]; then
    return 0
  else
    echo "  ❌ assert_eq failed${msg:+ ($msg)}"
    echo "     expected: $expected"
    echo "     actual:   $actual"
    return 1
  fi
}

# assert_contains <haystack> <needle> [<message>]
assert_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="${3:-}"
  if [[ "$haystack" == *"$needle"* ]]; then
    return 0
  else
    echo "  ❌ assert_contains failed${msg:+ ($msg)}"
    echo "     haystack: $haystack"
    echo "     needle:   $needle"
    return 1
  fi
}

# assert_exit <expected_code> <command-with-args...>
assert_exit() {
  local expected="$1"
  shift
  "$@" >/dev/null 2>&1
  local actual=$?
  if [[ "$expected" == "$actual" ]]; then
    return 0
  else
    echo "  ❌ assert_exit failed"
    echo "     expected exit code: $expected"
    echo "     actual exit code:   $actual"
    echo "     command: $*"
    return 1
  fi
}

export -f assert_eq assert_contains assert_exit

# ---- 测试发现与执行 ----

if [[ ! -d "$TARGET_DIR" ]]; then
  echo "ERROR: target directory not found: $TARGET_DIR"
  exit 2
fi

# 收集 test-*.sh（用 while-read 以兼容 macOS 默认 bash 3.2，没有 mapfile）
TEST_FILES=()
while IFS= read -r line; do
  TEST_FILES+=("$line")
done < <(find "$TARGET_DIR" -name "test-*.sh" -type f | sort)

if [[ ${#TEST_FILES[@]} -eq 0 ]]; then
  echo "WARNING: no test files found under $TARGET_DIR (pattern: test-*.sh)"
  exit 0
fi

echo "Running tests under: $TARGET_DIR"
echo "Found ${#TEST_FILES[@]} test file(s)"
echo

for tf in "${TEST_FILES[@]}"; do
  rel="${tf#$ROOT/}"
  echo "→ $rel"

  # source 文件以加载 it_xxx 函数
  # 用子 shell 隔离每个文件的环境
  while read -r fn; do
    # 在子 shell 中跑单个 it 函数（隔离 set -e、副作用）
    if (set +u; source "$tf"; "$fn") >/tmp/run-tests-out-$$ 2>&1; then
      echo "  ✓ $fn"
      PASS=$((PASS + 1))
    else
      echo "  ✗ $fn"
      sed 's/^/      /' /tmp/run-tests-out-$$
      FAIL=$((FAIL + 1))
      FAIL_DETAILS+=("$rel::$fn")
    fi
    rm -f /tmp/run-tests-out-$$
  done < <(grep -oE '^[[:space:]]*(function[[:space:]]+)?it_[a-zA-Z0-9_]+' "$tf" | sed 's/^[[:space:]]*//; s/^function[[:space:]]*//')
done

echo
echo "─────────────────────────────────────────"
echo "Tests: $((PASS + FAIL))   PASS: $PASS   FAIL: $FAIL"

if [[ $FAIL -gt 0 ]]; then
  echo
  echo "Failed tests:"
  for d in "${FAIL_DETAILS[@]}"; do
    echo "  - $d"
  done
  exit 1
fi

exit 0
