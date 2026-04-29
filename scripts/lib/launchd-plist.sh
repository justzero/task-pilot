#!/usr/bin/env bash
# scripts/lib/launchd-plist.sh — plist parsing helpers (plutil + jq)
#
# Used by task-loop SKILL.md 5c-3 步骤 3 to extract daemon metadata without
# resorting to fragile full-file grep (which can mistake a string inside
# ProgramArguments for the Label).
#
# Functions:
#   extract_plist_label <plist>
#     Returns: the Label string, or empty + nonzero exit on failure
#
#   extract_plist_program_args <plist>
#     Returns: ProgramArguments array, one element per line (empty if missing)
#
#   extract_plist_watch_paths <plist>
#     Returns: WatchPaths array, one element per line (empty if missing)
#
#   plist_references_any_path <plist> <target_paths>
#     target_paths: newline-separated set of pre-normalized paths
#     Returns: 0 if any plist string matches any target path, 1 otherwise
#
# All functions guard against missing plutil/jq with a non-zero exit so callers
# can fail-soft (per SKILL.md 5c-3 步骤 1 platform-detection unwritten rule).

extract_plist_label() {
  local plist="$1"
  command -v plutil >/dev/null 2>&1 || { echo ""; return 2; }
  # `-o -` is CRITICAL: without it, plutil overwrites the source plist with the
  # extracted value (destructive default behavior — silently corrupts fixtures
  # and any real plist on disk). Always send output to stdout via `-o -`.
  # Note: plutil writes ERRORS to stdout (not stderr) — gate on exit code, not
  # on stream redirection.
  local out exit_code
  out=$(plutil -extract Label raw -o - "$plist" 2>/dev/null)
  exit_code=$?
  if [[ $exit_code -ne 0 ]]; then
    echo ""
    return $exit_code
  fi
  echo "$out"
}

extract_plist_program_args() {
  local plist="$1"
  command -v plutil >/dev/null 2>&1 || { echo ""; return 2; }
  command -v jq      >/dev/null 2>&1 || { echo ""; return 2; }
  local json exit_code
  json=$(plutil -extract ProgramArguments json -o - "$plist" 2>/dev/null)
  exit_code=$?
  [[ $exit_code -ne 0 ]] && return 0  # missing key or invalid plist → empty
  echo "$json" | jq -r '.[]?' 2>/dev/null
}

extract_plist_watch_paths() {
  local plist="$1"
  command -v plutil >/dev/null 2>&1 || { echo ""; return 2; }
  command -v jq      >/dev/null 2>&1 || { echo ""; return 2; }
  local json exit_code
  # WatchPaths key may be missing — exit 0 with empty output (graceful)
  json=$(plutil -extract WatchPaths json -o - "$plist" 2>/dev/null)
  exit_code=$?
  [[ $exit_code -ne 0 ]] && return 0
  echo "$json" | jq -r '.[]?' 2>/dev/null
}

plist_references_any_path() {
  local plist="$1"
  local target_paths="$2"

  local args watches
  args=$(extract_plist_program_args "$plist")
  watches=$(extract_plist_watch_paths "$plist")

  # Collect all plist-side strings into a single newline-separated blob
  local plist_strings
  plist_strings=$(printf '%s\n%s' "$args" "$watches")

  # Iterate target paths and check exact-line match in plist_strings
  local target
  while IFS= read -r target; do
    [[ -z "$target" ]] && continue
    if printf '%s\n' "$plist_strings" | grep -Fxq "$target"; then
      return 0
    fi
  done <<< "$target_paths"

  return 1
}
