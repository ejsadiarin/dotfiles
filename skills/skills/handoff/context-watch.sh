#!/usr/bin/env bash
# Watches how full the context is and how much of the plan's usage limits is gone, and asks the agent to run the
# handoff skill before either runs out.
#   record        (from the status line) remember this session's tokens and limits; JSON on stdin, see below
#   check         (Stop and PostToolUse hooks) at a threshold, ask for a handoff: once per session for the context,
#                 once per window for a usage limit. Subagents are asked to commit and stop, earlier than the session.
#                 At a usage limit a script first writes a bare handoff (bare-handoff.sh), which costs no usage.
#   spawn         (PreToolUse hook on Agent and Workflow) refuse new subagents close to a usage limit
#   cut-off       (StopFailure hook) a usage limit ended the turn: bring the bare handoff up to date, continue after the reset
#   limited [id]  say which usage limit is reached (exit 0), or nothing (exit 1); auto-continue.sh waits for its reset
#   reset [id] [error text]  when all reached limits are over, in epoch seconds; the text may name one not recorded yet
#   own [id]      print the handoff to continue from: a real one of the last half hour, else this session's bare one
#   session-start (SessionStart hook) share the notes with other computers, tell a new session about a waiting handoff
#   path          print where the next handoff for this project goes
#   status [id]   what is known, for people and for tools without hooks
# Context threshold: HANDOFF_AT tokens, else 500k, or 80 % of a smaller context window.
# One session only: write a token count to ~/.claude/state/context/<session id>.limit.
# Usage threshold: 95 % of the 5-hour limit, which can go by several points a minute, and 98 % of any other. Without a
# 5-hour limit the weekly one takes its place, with all three of its thresholds; without any (pay by use) none counts.
# HANDOFF_USAGE_AT: one percentage for all of them instead; 0 switches it off, and the two below with it.
# For the 5-hour limit (or the weekly one in its place): HANDOFF_NO_SUBAGENTS_AT (85) no new subagents, HANDOFF_SUBAGENTS_STOP_AT (90) running
# ones stop. Other limits use the threshold above for both, since they can stay that high for days.
#
# `record` reads Claude Code's status line JSON, or this from any other tool; every part may be missing:
#   {"session_id": "…", "context": {"used": 123000, "size": 1000000},
#    "limits": [{"name": "5-hour", "percent": 97.5, "resets_at": <epoch seconds or ISO time>}]}
# `check` reads {"session_id": "…", "hook_event_name": "Stop"}. HANDOFF_STATE: where all of it is kept.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state="${HANDOFF_STATE:-$HOME/.claude/state/context}"
mkdir -p "$state"
usage_at="${HANDOFF_USAGE_AT:-}" # empty: 95 for the 5-hour limit, 98 for the others
tab=$'\t'

project_dir() { # one folder per repo, shared by its worktrees
  local dir="${1:-$PWD}" common
  common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && dir=$(dirname "$common")
  # The notes repository beside a project (<project>-notes) belongs to it: the handoff's last step runs its sync there.
  [ "${dir%-notes}" = "$dir" ] || [ ! -e "${dir%-notes}/.git" ] || dir="${dir%-notes}"
  printf '%s/.claude/handoffs/%s' "$HOME" "$(printf '%s' "$dir" | tr -c 'A-Za-z0-9\n' '-')"
}

# Limits at or over the threshold whose window is still running, a line each: name, percent, reset (0: unknown).
over() { # file, threshold for the leading limit if it is another
  [ -f "$1" ] && [ "$usage_at" != 0 ] || return 0
  local lead=weekly; grep -q '^5-hour' "$1" && lead=5-hour
  awk -F'\t' -v lead="$lead" -v at="$usage_at" -v five="${2:-}" -v now="$(date +%s)" '$2 + 0 >= ($1 == lead && five != "" ? five : at != "" ? at : $1 == lead ? 95 : 98) + 0 && ($3 == 0 || $3 > now)' "$1"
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

# Beside the real handoffs, by session; "-bare" sorts before one of the same minute. A session refreshes its own for an hour,
# so that a real handoff written in between stays the latest.
bare() { # session, transcript, folder, why
  local f=""
  [ -f "$state/$1.bare" ] && read -r f < "$state/$1.bare"
  if [ -z "$f" ] || [ -f "$f.used" ] || [ -z "$(find "$f" -mmin -60 2>/dev/null)" ]; then
    f="$(project_dir "$3")/$(date '+%Y-%m-%d-%H%M')-bare-${1:0:8}.md"
    mkdir -p "$(dirname "$f")"; printf '%s\n' "$f" > "$state/$1.bare"
  fi
  bash "$here/bare-handoff.sh" "$f" "$2" "$3" "$4" 2>/dev/null
}
# By name, which is its date: file times mean nothing on another computer, and other notes lie beside the handoffs.
# A real one counts over a bare one that came up to half an hour after it: both are about the same stop, and the agent
# may have got its file name before the limit was reached.
latest() {
  ls "$(project_dir "$1")"/20??-??-??-????{,-bare-*}.md 2>/dev/null | LC_ALL=C sort | awk '
    { n = $0; sub(/.*\//, "", n); at = ((substr(n, 1, 4) * 372 + substr(n, 6, 2) * 31 + substr(n, 9, 2)) * 24 + substr(n, 12, 2)) * 60 + substr(n, 14, 2)
      last = $0; lastat = at; if (n !~ /-bare-/) { real = $0; realat = at } }
    END { if (last) print (real && lastat - realat <= 30 ? real : last) }'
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
    IFS="$tab" read -r id event agent active transcript cwd < <(jq -r '[.session_id // "-", .hook_event_name // "-", (.agent_id // "-"), (.stop_hook_active // false), (.transcript_path // "-"), (.cwd // "-")] | @tsv')
    # A finished handoff that was armed for it: this pane clears and continues by itself (auto-continue.sh).
    [ "$event" = "Stop" ] && [ "$agent" = "-" ] && bash "$here/auto-continue.sh" stopped "$id" "$transcript"
    [ "$active" != "true" ] || exit 0

    # The plan's limits come first: nothing can go on after them, and nobody can write a handoff then.
    new="" base="$state/$id" five=""
    [ "$agent" = "-" ] || { base="$state/$id.$agent"; five="${HANDOFF_SUBAGENTS_STOP_AT:-90}"; }
    while IFS="$tab" read -r name pct reset; do
      [ -n "$name" ] || continue
      f=$(flag "$base" "$name" "$reset")
      [ -f "$f" ] || { touch "$f"; new+="$name$tab$pct$tab$reset"$'\n'; }
    done < <(over "$state/$id.usage" "$five")
    if [ -n "$new" ]; then
      what=$(printf '%s' "$new" | told)
      [ ! -f "$transcript" ] || bare "$id" "$transcript" "$cwd" "${what%; }"
      if [ "$agent" != "-" ]; then
        ask "$event" "Usage limit nearly reached: ${what%; }. Stop here: start nothing new, commit your work as a wip on your own branch, stop the processes you started, and end with a short report: what is done, what is not, the next step."
      else
        touch "$state/$id.asked" # one handoff is enough
        ask "$event" "Usage limit nearly reached: ${what%; }. Little usage is left, so be brief. A script has saved a bare handoff (git state, subagents, last messages); yours adds what only you know. Start nothing new, have subagents commit and stop, then run the handoff skill for the reason \"usage limit\". Its last step arms the automatic continue, which waits for the reset."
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
  spawn)
    IFS="$tab" read -r id < <(jq -r '.session_id // "-"')
    file="$state/$id.usage"; [ -f "$file" ] || file="$state/last-usage"
    said=$(over "$file" "${HANDOFF_NO_SUBAGENTS_AT:-85}" | told)
    [ -n "$said" ] || exit 0
    jq -n --arg r "No new subagents this close to a usage limit: ${said%; }. Do the work yourself in small steps, or leave it until the reset and say so. The threshold is HANDOFF_NO_SUBAGENTS_AT in ~/.claude/settings.json; only the user changes it." \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
    ;;
  cut-off)
    IFS="$tab" read -r id transcript cwd said < <(jq -r '[.session_id // "-", (.transcript_path // "-"), (.cwd // "-"), ((.last_assistant_message // "-") | .[0:300] | gsub("\\s"; " "))] | @tsv')
    [ "$usage_at" != 0 ] && [ -f "$transcript" ] || exit 0
    bare "$id" "$transcript" "$cwd" "a usage limit ended the turn"
    bash "$here/auto-continue.sh" cut-off "$id" "$transcript" "$(cat "$state/$id.bare" 2>/dev/null)" "$(bash "$0" reset "$id" "$said")"
    ;;
  limited)
    file="$state/${2:-${CLAUDE_CODE_SESSION_ID:-last-usage}}"
    [ "$file" = "$state/last-usage" ] || file+=".usage"
    [ -f "$file" ] || file="$state/last-usage"
    said=$(over "$file" | told)
    [ -n "$said" ] || exit 1
    printf '%s\n' "${said%; }"
    ;;
  reset)
    file="$state/${2:-none}.usage"; [ -f "$file" ] || file="$state/last-usage"
    { over "$file"; [ ! -f "$file" ] || awk -F'\t' -v now="$(date +%s)" -v said="${3:-}" '$3 > now && said ~ /hit your/ && (($1 == "5-hour" && said ~ /5-hour|session/) || ($1 == "weekly" && said ~ /weekly/))' "$file"; } \
      | awk -F'\t' '$3 > max { max = $3 } END { if (max) print max }'
    ;;
  own)
    f=$(ls "$(project_dir)"/20??-??-??-????.md 2>/dev/null | sort | tail -1)
    if [ -n "$f" ] && [ ! -f "$f.used" ] && [ -n "$(find "$f" -mmin -30)" ]; then echo "$f"; else cat "$state/${2:-none}.bare" 2>/dev/null; fi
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
    # The one this pane was cleared for, if any: another session of the project may have written a later one.
    latest=$(bash "$here/auto-continue.sh" next "${source:-}"); [ -f "$latest" ] || latest=$(latest "${cwd:-$PWD}")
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
    if [ -n "$usage_at" ]; then echo "handoff at: $usage_at % of a usage limit"; else echo "handoff at: 95 % of the 5-hour limit, 98 % of any other"; fi
    echo "5-hour limit, or the weekly one without it: no new subagents from ${HANDOFF_NO_SUBAGENTS_AT:-85} %, running ones stop at ${HANDOFF_SUBAGENTS_STOP_AT:-90} %; at once: ${CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS:-no limit set}"
    ;;
  *) echo "usage: context-watch.sh record|check|spawn|cut-off|limited|reset|own|session-start|path|status" >&2; exit 1 ;;
esac
exit 0
