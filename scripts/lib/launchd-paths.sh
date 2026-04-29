#!/usr/bin/env bash
# scripts/lib/launchd-paths.sh — path normalization for 5c-3 target_paths set
#
# Used by task-loop SKILL.md 5c-3 步骤 2 to expand a single raw path
# (from task's "## 上下文 → 相关文件") into all 4 forms that might appear in a
# plist's ProgramArguments / WatchPaths.
#
# Why 4 forms? Plists are written by hand or by various tools and may store the
# same script path as any of:
#   /Users/me/foo.py            (absolute)
#   $HOME/foo.py                (env-var, no braces — most common)
#   ~/foo.py                    (tilde)
#   /Users/me/foo.py            (realpath, after symlink resolution)
#
# Output: newline-separated set, deduplicated.
# When the path is NOT under $HOME, only abs+real forms are emitted (no tilde/HOME
# coercion — those make no sense for /usr/local/... etc).
#
# Usage:
#   source scripts/lib/launchd-paths.sh
#   forms=$(normalize_path "~/foo.py")
#   # → "/Users/me/foo.py\n/Users/me/foo.py\n$HOME/foo.py\n~/foo.py"

normalize_path() {
  local raw="$1"

  # Step 1: expand ~ and $HOME / ${HOME} forms safely (no eval — defensive even
  # though raw_path comes from trusted task author)
  # NOTE: in `${var#pattern}`, bash tilde-expands `~/` in the pattern → `$HOME/`,
  # which means `${var#~/}` would NOT strip a literal `~/` prefix. Quote the
  # pattern to disable tilde expansion: `${var#"~/"}`.
  local abs="$raw"
  case "$abs" in
    "~"|"~/"*)               abs="$HOME/${abs#"~/"}"; abs="${abs%/}" ;;
    "\$HOME"|"\$HOME/"*)     abs="$HOME/${abs#"\$HOME/"}" ;;
    "\${HOME}"|"\${HOME}/"*) abs="$HOME/${abs#"\${HOME}/"}" ;;
  esac

  # Step 2: realpath to resolve symlinks (fall back to abs if path doesn't exist)
  local real
  real="$(realpath "$abs" 2>/dev/null || echo "$abs")"

  # Step 3: only emit tilde/HOME forms if abs is under $HOME
  local out=()
  out+=("$abs")
  [[ "$real" != "$abs" ]] && out+=("$real")

  if [[ "$abs" == "$HOME"/* ]]; then
    local rel="${abs#$HOME/}"
    out+=("\$HOME/$rel")
    out+=("~/$rel")
  fi

  # Dedup and emit (preserve order)
  local seen=""
  local item
  for item in "${out[@]}"; do
    if [[ ":$seen:" != *":$item:"* ]]; then
      echo "$item"
      seen="$seen:$item"
    fi
  done
}
