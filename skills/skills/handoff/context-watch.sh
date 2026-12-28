#!/usr/bin/env bash
# Watches how full the context is and asks Claude to run the handoff skill before it runs out.
#   record        (from the status line) remember this session's token count
#   check         (Stop and PostToolUse hooks) at the threshold, ask for a handoff, once per session
#   session-start (SessionStart hook) share the notes with other computers, tell a new session about a waiting handoff
#   path          print where the next handoff for this project goes
# Threshold: HANDOFF_AT tokens, else 500k, or 80 % of a smaller context window.
# One session only: write a token count to ~/.claude/state/context/<session id>.limit.
set -uo pipefail
state="$HOME/.claude/state/context"
mkdir -p "$state"

project_dir() { # one folder per repo, shared by its worktrees
  local dir="${1:-$PWD}" common
  common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && dir=$(dirname "$common")
  printf '%s/.claude/handoffs/%s' "$HOME" "$(printf '%s' "$dir" | tr -c 'A-Za-z0-9\n' '-')"
}

case "${1:-}" in
  record)
    IFS=$'\t' read -r id used size < <(jq -r '(.context_window // {}) as $c | ($c.current_usage // {}) as $u
      | [.session_id // "", ($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0) + ($u.cache_read_input_tokens // 0), $c.context_window_size // 0] | @tsv')
    [ -n "${id:-}" ] && [ "${used:-0}" -gt 0 ] && printf '%s %s\n' "$used" "$size" > "$state/$id"
    find "$state" -type f -mtime +14 -delete 2>/dev/null
    ;;
  check)
    IFS=$'\t' read -r id event agent active transcript < <(jq -r '[.session_id // "-", .hook_event_name // "-", (.agent_id // "-"), (.stop_hook_active // false), (.transcript_path // "-")] | @tsv')
    # A finished handoff that was armed for it: this pane clears and continues by itself (auto-continue.sh).
    [ "$event" = "Stop" ] && [ "$agent" = "-" ] && bash "$(dirname "${BASH_SOURCE[0]}")/auto-continue.sh" stopped "$id" "$transcript"
    # Subagents share the session id but not its context.
    [ "$agent" = "-" ] && [ "$active" != "true" ] && [ -f "$state/$id" ] && [ ! -f "$state/$id.asked" ] || exit 0
    read -r used size < "$state/$id"
    limit=$((size * 80 / 100)); [ "$limit" -gt 500000 ] && limit=500000
    limit="${HANDOFF_AT:-$limit}"
    [ -f "$state/$id.limit" ] && read -r limit < "$state/$id.limit"
    [ "$limit" -gt 0 ] && [ "$used" -ge "$limit" ] || exit 0
    touch "$state/$id.asked"
    note="Context has reached the handoff point: $((used / 1000))k of $((size / 1000))k tokens. The user does not want to compact. Finish the step in hand, start nothing new, then run the handoff skill."
    if [ "$event" = "Stop" ]; then
      jq -n --arg r "$note" '{decision: "block", reason: $r}'
    else
      jq -n --arg r "$note" --arg e "$event" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $r}}'
    fi
    ;;
  session-start)
    IFS=$'\t' read -r cwd source < <(jq -r '[.cwd // "", .source // ""] | @tsv')
    # A project with a notes repository beside it (<project>-notes/notes.sh) is brought in step first; silent unless it fails.
    if common=$(git -C "${cwd:-$PWD}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && [ -x "$(dirname "$common")-notes/notes.sh" ]; then
      said=$(AURELITH_DIR="$(dirname "$common")" timeout 20 "$(dirname "$common")-notes/notes.sh" sync 2>&1 </dev/null) \
        || printf 'The shared notes are not in step (%s). Say so, and run %s sync once before relying on them.\n' "$(printf '%s' "$said" | tail -1)" "$(dirname "$common")-notes/notes.sh"
    fi
    bash "$(dirname "${BASH_SOURCE[0]}")/auto-continue.sh" started "${source:-}"
    # By name, which is its date: file times mean nothing on another computer, and other notes lie beside the handoffs.
    latest=$(ls "$(project_dir "${cwd:-$PWD}")"/20??-??-??-????.md 2>/dev/null | sort | tail -1)
    [ -n "$latest" ] && [ ! -f "$latest.used" ] && [ -n "$(find "$latest" -mtime -7)" ] || exit 0
    printf 'A handoff from the previous session is waiting: %s (written %s). If the user says "continue" or refers to earlier work, read it in full before doing anything else, then run: touch "%s.used". If they ask for something unrelated, just mention that it exists.\n' \
      "$latest" "$(date -r "$latest" '+%Y-%m-%d %H:%M')" "$latest"
    ;;
  path)
    dir=$(project_dir)
    mkdir -p "$dir"
    printf '%s/%s.md\n' "$dir" "$(date '+%Y-%m-%d-%H%M')"
    ;;
  *) echo "usage: context-watch.sh record|check|session-start|path" >&2; exit 1 ;;
esac
exit 0
