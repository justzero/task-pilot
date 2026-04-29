#!/usr/bin/env bash
# scripts/lib/launchd-domain.sh — domain inference for launchctl bootstrap/bootout
#
# Used by task-loop SKILL.md 5c-3 步骤 3 to decide which launchctl domain to use
# for a given plist path. Extracted to a real shell function so it can be unit-tested
# (see tests/skills/task-loop/test-5c-3-domain.sh).
#
# Returns one of:
#   "gui/<uid>"  — user-level daemon (LaunchAgents anywhere, or user LaunchDaemons)
#   "skip"       — system-level LaunchDaemon (needs sudo, task-loop won't auto-touch)
#                  OR path doesn't look like a launchd plist at all
#
# Reference: SKILL.md "domain 推断" 表 (4 rows):
#   ~/Library/LaunchAgents/...   → gui/$uid (normal)
#   ~/Library/LaunchDaemons/...  → gui/$uid (rare but valid)
#   /Library/LaunchAgents/...    → gui/$uid (normal)
#   /Library/LaunchDaemons/...   → skip (system-level, needs sudo)
#
# Usage:
#   source scripts/lib/launchd-domain.sh
#   domain=$(infer_domain "$HOME/Library/LaunchAgents/com.example.foo.plist")
#   # → "gui/501"

infer_domain() {
  local plist_path="$1"
  local uid
  uid="$(id -u)"

  # Normalize: expand ~ if present
  case "$plist_path" in
    "~/"*) plist_path="$HOME/${plist_path#~/}" ;;
  esac

  case "$plist_path" in
    "$HOME/Library/LaunchAgents/"*.plist)   echo "gui/$uid"; return 0 ;;
    "$HOME/Library/LaunchDaemons/"*.plist)  echo "gui/$uid"; return 0 ;;
    "/Library/LaunchAgents/"*.plist)        echo "gui/$uid"; return 0 ;;
    "/Library/LaunchDaemons/"*.plist)       echo "skip"; return 0 ;;
    *)                                       echo "skip"; return 0 ;;
  esac
}
