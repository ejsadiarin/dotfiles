#!/usr/bin/env bash
# Watches how full the context is and asks Claude to run the handoff skill before it runs out.
#   record        (from the status line) remember this session's token count
#   check         (Stop and PostToolUse hooks) at the threshold, ask for a handoff, once per session
#   session-start (SessionStart hook) tell a new session about a waiting handoff
#   path          print where the next handoff for this project goes
# Threshold: HANDOFF_AT tokens, else 80 % of the context window (800k of 1M).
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
    IFS=$'\t' read -r id event agent active < <(jq -r '[.session_id // "-", .hook_event_name // "-", (.agent_id // "-"), (.stop_hook_active // false)] | @tsv')
    # Subagents share the session id but not its context.
    [ "$agent" = "-" ] && [ "$active" != "true" ] && [ -f "$state/$id" ] && [ ! -f "$state/$id.asked" ] || exit 0
    read -r used size < "$state/$id"
    limit="${HANDOFF_AT:-$((size * 80 / 100))}"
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
    cwd=$(jq -r '.cwd // empty')
    latest=$(ls -t "$(project_dir "${cwd:-$PWD}")"/*.md 2>/dev/null | head -1)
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
