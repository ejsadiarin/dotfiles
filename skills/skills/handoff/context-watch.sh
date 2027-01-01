#!/usr/bin/env bash
# Watches how full the context is and how much of the plan's usage limits is gone, and asks the agent to run the
# handoff skill before either runs out.
#   record        (from the status line) remember this session's tokens and limits; JSON on stdin, see below
#   check         (Stop and PostToolUse hooks) at a threshold, ask for a handoff: once per session for the context,
#                 once per window for a usage limit. Subagents are asked to commit and stop at a usage limit.
#   limited [id]  say which usage limit is reached (exit 0), or nothing (exit 1); auto-continue.sh never goes on then
#   session-start (SessionStart hook) share the notes with other computers, tell a new session about a waiting handoff
#   path          print where the next handoff for this project goes
#   status [id]   what is known, for people and for tools without hooks
# Context threshold: HANDOFF_AT tokens, else 500k, or 80 % of a smaller context window.
# One session only: write a token count to ~/.claude/state/context/<session id>.limit.
# Usage threshold: HANDOFF_USAGE_AT percent (98; 0 switches it off). Only limits the plan reports count: without a
# 5-hour limit the weekly one stands alone, without any (pay by use) none does.
#
# `record` reads Claude Code's status line JSON, or this from any other tool; every part may be missing:
#   {"session_id": "…", "context": {"used": 123000, "size": 1000000},
#    "limits": [{"name": "5-hour", "percent": 97.5, "resets_at": <epoch seconds or ISO time>}]}
# `check` reads {"session_id": "…", "hook_event_name": "Stop"}. HANDOFF_STATE: where all of it is kept.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state="${HANDOFF_STATE:-$HOME/.claude/state/context}"
mkdir -p "$state"
usage_at="${HANDOFF_USAGE_AT:-98}"
tab=$'\t'

project_dir() { # one folder per repo, shared by its worktrees
  local dir="${1:-$PWD}" common
  common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && dir=$(dirname "$common")
  printf '%s/.claude/handoffs/%s' "$HOME" "$(printf '%s' "$dir" | tr -c 'A-Za-z0-9\n' '-')"
}

# Limits at or over the threshold whose window is still running, a line each: name, percent, reset (0: unknown).
over() {
  [ -f "$1" ] && [ "$usage_at" != 0 ] || return 0
  awk -F'\t' -v at="$usage_at" -v now="$(date +%s)" '$2 + 0 >= at + 0 && ($3 == 0 || $3 > now)' "$1"
}
when() { if [ "$1" -gt 0 ]; then date -d "@$1" '+%a %H:%M' 2>/dev/null || date -r "$1" '+%a %H:%M'; else echo "an unknown time"; fi; }
told() { while IFS="$tab" read -r name pct reset; do printf '%s limit at %s %%, resets %s; ' "$name" "$pct" "$(when "$reset")"; done; }
# One flag for each window. Its reset time may wander by seconds between two answers.
flag() { printf '%s.asked-%s-%s' "$1" "$(printf '%s' "$2" | tr -c 'A-Za-z0-9' '-')" $((($3 + 300) / 600)); }

ask() { # event, text
  if [ "$1" = "Stop" ] || [ "$1" = "SubagentStop" ]; then
    jq -n --arg r "$2" '{decision: "block", reason: $r}'
  else
    jq -n --arg r "$2" --arg e "$1" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $r}}'
  fi
}

case "${1:-}" in
  record)
    input=$(cat)
    IFS="$tab" read -r id used size < <(printf '%s' "$input" | jq -r '(.context_window // {}) as $c | ($c.current_usage // {}) as $u
      | [.session_id // "", (.context.used // (($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0) + ($u.cache_read_input_tokens // 0))), (.context.size // $c.context_window_size // 0)] | @tsv')
    [ -n "${id:-}" ] || exit 0
    [ "${used:-0}" -gt 0 ] && printf '%s %s\n' "$used" "$size" > "$state/$id"
    limits=$(printf '%s' "$input" | jq -r '
      def epoch: if . == null then 0 elif type == "number" then floor else (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | (fromdateiso8601? // 0)) end;
      (.limits // [(.rate_limits // {}) | (.five_hour // empty | {name: "5-hour", percent: .used_percentage, resets_at}), (.seven_day // empty | {name: "weekly", percent: .used_percentage, resets_at})])[]
      | select(.percent != null) | [.name, .percent, (.resets_at | epoch)] | @tsv')
    # Before the first answer of a session there are none: what is known stays.
    if [ -n "$limits" ]; then
      printf '%s\n' "$limits" > "$state/$id.usage.$$" && mv "$state/$id.usage.$$" "$state/$id.usage"
      cp "$state/$id.usage" "$state/last.$$" && mv "$state/last.$$" "$state/last-usage"
    fi
    find "$state" -type f -mtime +14 -delete 2>/dev/null
    ;;
  check)
    IFS="$tab" read -r id event agent active transcript < <(jq -r '[.session_id // "-", .hook_event_name // "-", (.agent_id // "-"), (.stop_hook_active // false), (.transcript_path // "-")] | @tsv')
    # A finished handoff that was armed for it: this pane clears and continues by itself (auto-continue.sh).
    [ "$event" = "Stop" ] && [ "$agent" = "-" ] && bash "$here/auto-continue.sh" stopped "$id" "$transcript"
    [ "$active" != "true" ] || exit 0

    # The plan's limits come first: nothing can go on after them, and nobody can write a handoff then.
    new="" base="$state/$id"
    [ "$agent" = "-" ] || base="$state/$id.$agent"
    while IFS="$tab" read -r name pct reset; do
      [ -n "$name" ] || continue
      f=$(flag "$base" "$name" "$reset")
      [ -f "$f" ] || { touch "$f"; new+="$name$tab$pct$tab$reset"$'\n'; }
    done < <(over "$state/$id.usage")
    if [ -n "$new" ]; then
      what=$(printf '%s' "$new" | told)
      if [ "$agent" != "-" ]; then
        ask "$event" "Usage limit nearly reached: ${what%; }. Stop here: start nothing new, commit your work as a wip on your own branch, stop the processes you started, and end with a short report: what is done, what is not, the next step."
      else
        touch "$state/$id.asked" # one handoff is enough
        ask "$event" "Usage limit nearly reached: ${what%; }. Little usage is left, so be brief. Start nothing new, have subagents commit and stop, then run the handoff skill for the reason \"usage limit\". Do not continue automatically afterwards: the user starts again after the reset."
      fi
      exit 0
    fi

    # Subagents share the session id but not its context.
    [ "$agent" = "-" ] && [ -f "$state/$id" ] && [ ! -f "$state/$id.asked" ] || exit 0
    read -r used size < "$state/$id"
    limit=$((size * 80 / 100)); [ "$limit" -gt 500000 ] && limit=500000
    limit="${HANDOFF_AT:-$limit}"
    [ -f "$state/$id.limit" ] && read -r limit < "$state/$id.limit"
    [ "$limit" -gt 0 ] && [ "$used" -ge "$limit" ] || exit 0
    touch "$state/$id.asked"
    ask "$event" "Context has reached the handoff point: $((used / 1000))k of $((size / 1000))k tokens. The user does not want to compact. Finish the step in hand, start nothing new, then run the handoff skill for the reason \"context\"."
    ;;
  limited)
    file="$state/${2:-${CLAUDE_CODE_SESSION_ID:-last-usage}}"
    [ "$file" = "$state/last-usage" ] || file+=".usage"
    [ -f "$file" ] || file="$state/last-usage"
    said=$(over "$file" | told)
    [ -n "$said" ] || exit 1
    printf '%s\n' "${said%; }"
    ;;
  session-start)
    IFS="$tab" read -r cwd source id < <(jq -r '[.cwd // "", .source // "", .session_id // ""] | @tsv')
    # A project with a notes repository beside it (<project>-notes/notes.sh) is brought in step first; silent unless it fails.
    if common=$(git -C "${cwd:-$PWD}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && [ -x "$(dirname "$common")-notes/notes.sh" ]; then
      said=$(AURELITH_DIR="$(dirname "$common")" timeout 20 "$(dirname "$common")-notes/notes.sh" sync 2>&1 </dev/null) \
        || printf 'The shared notes are not in step (%s). Say so, and run %s sync once before relying on them.\n' "$(printf '%s' "$said" | tail -1)" "$(dirname "$common")-notes/notes.sh"
    fi
    bash "$here/auto-continue.sh" started "${source:-}"
    # Opened with a limit already reached: the user knows, and no handoff is asked for again in that window.
    while IFS="$tab" read -r name pct reset; do
      [ -n "$name" ] && [ -n "$id" ] && touch "$(flag "$state/$id" "$name" "$reset")"
    done < <(over "$state/last-usage")
    if said=$(bash "$0" limited last-usage); then printf 'Usage is nearly gone (%s). Do only small things the user asks for, and say so.\n' "$said"; fi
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
  status)
    id="${2:-${CLAUDE_CODE_SESSION_ID:-}}"
    [ -n "$id" ] && [ -f "$state/$id" ] && { read -r used size < "$state/$id"; echo "context: $((used / 1000))k of $((size / 1000))k tokens"; } || echo "context: unknown"
    file="$state/$id.usage"; [ -n "$id" ] && [ -f "$file" ] || file="$state/last-usage"
    if [ -s "$file" ]; then while IFS="$tab" read -r name pct reset; do echo "$name limit: $pct %, resets $(when "$reset")"; done < "$file"; else echo "usage limits: none known"; fi
    echo "handoff at: $usage_at % of a usage limit"
    ;;
  *) echo "usage: context-watch.sh record|check|limited|session-start|path|status" >&2; exit 1 ;;
esac
exit 0
