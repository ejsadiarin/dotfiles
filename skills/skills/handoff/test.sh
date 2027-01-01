#!/usr/bin/env bash
# Checks the watcher without an agent: bash test.sh. Everything happens in a folder of its own.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOME=$(mktemp -d); export HOME HANDOFF_STATE="$HOME/state" TMUX_PANE="" TMUX=""
unset HANDOFF_AT HANDOFF_USAGE_AT CLAUDE_CODE_SESSION_ID
trap 'rm -rf "$HOME"' EXIT
cd "$HOME" || exit 1
bad=0 later=$(($(date +%s) + 7200)) past=$(($(date +%s) - 60))
w() { bash "$here/context-watch.sh" "$@"; }
is() { if [[ "$2" == *"$3"* ]] && { [ -n "$3" ] || [ -z "$2" ]; }; then echo "ok   $1"; else echo "FAIL $1: got '$2'"; bad=1; fi; }
# session, tokens, 5-hour %, weekly % (- : the plan has none), reset of the 5-hour window
claude() {
  jq -n --arg id "$1" --argjson t "$2" --arg h "$3" --arg d "$4" --argjson r "${5:-$later}" '{session_id: $id, context_window: {context_window_size: 1000000, current_usage: {input_tokens: $t}}}
    + (if $h == "-" and $d == "-" then {} else {rate_limits: ((if $h == "-" then {} else {five_hour: {used_percentage: ($h | tonumber), resets_at: $r}} end) + (if $d == "-" then {} else {seven_day: {used_percentage: ($d | tonumber), resets_at: $r}} end))} end)' | w record
}
hook() { jq -n --arg id "$1" --arg e "$2" --arg a "${3:-}" '{session_id: $id, hook_event_name: $e} + (if $a == "" then {} else {agent_id: $a} end)' | w check; }

claude a 1000 97.9 50;           is "under both limits: quiet" "$(hook a Stop)" ""
claude a 1000 98 50; out=$(hook a PostToolUse)
is "5-hour limit at 98 %" "$out" "5-hour limit at 98 %"; is "… tells the reason" "$out" 'usage limit'
is "… asked once in a window" "$(hook a Stop)" ""
claude a 1000 98.4 50 $((later + 1)); is "… also when the reset wanders by a second" "$(hook a Stop)" ""
claude a 1000 98 50 $((later + 18000)); is "… again in the next window" "$(hook a Stop)" '"decision": "block"'
claude b 1000 - 98.5;            is "no 5-hour limit: the weekly one alone" "$(hook b Stop)" "weekly limit at 98.5 %"
claude c 1000 - 40;              is "no 5-hour limit, week fine: quiet" "$(hook c Stop)" ""
claude d 1000 - -;               is "no limits at all: quiet" "$(hook d Stop)" ""
claude e 1000 100 50 "$past";    is "a window that is over does not count" "$(hook e Stop)" ""
claude f 510000 10 10;           is "context at 500k" "$(hook f Stop)" 'reason \"context\"'
claude g 510000 99 10; out=$(hook g Stop)
is "both at once: the limit wins" "$out" "usage limit"; is "… and one handoff is enough" "$(hook g Stop)" ""
claude h 510000 99 10; out=$(hook h PostToolUse helper1)
is "a subagent commits and stops" "$out" "commit your work"; is "… each of them" "$(hook h PostToolUse helper2)" "commit your work"
is "… and the main session is still asked" "$(hook h Stop)" "handoff skill"
claude i 510000 10 10;           is "a subagent does not hear of the context" "$(hook i PostToolUse helper)" ""
HANDOFF_USAGE_AT=90; export HANDOFF_USAGE_AT; claude j 1 91 1; is "another threshold" "$(hook j Stop)" "at 91 %"
HANDOFF_USAGE_AT=0;              claude k 1 99 99; is "switched off" "$(hook k Stop)" ""; unset HANDOFF_USAGE_AT
jq -n --arg t "$(date -u -d "@$later" +%FT%TZ)" '{session_id: "l", context: {used: 5, size: 200000}, limits: [{name: "monthly", percent: 99, resets_at: $t}]}' | w record
is "another tool's own limits" "$(hook l Stop)" "monthly limit at 99 %"
out=$(jq -n '{cwd: "/", source: "startup", session_id: "m"}' | w session-start); is "a session opened at the limit is told" "$out" "nearly gone"
jq -n --argjson r "$later" '{session_id: "m", context: {used: 5, size: 200000}, limits: [{name: "monthly", percent: 99, resets_at: $r}]}' | w record
is "… and not asked for a handoff again" "$(hook m Stop)" ""

# The automatic continue.
touch "$(w path)"
arm() { TMUX_PANE=%9 TMUX=/tmp/none,1,1 CLAUDE_CODE_SESSION_ID=$1 bash "$here/auto-continue.sh" arm; }
is "after a full context it goes on by itself" "$(arm f)" "armed: 30s"
is "at a usage limit it never does" "$(arm g)" "not armed: usage limit"
is "… nor with a context handoff at the limit" "$(arm h)" "not armed: usage limit"
is "… but it does once the window is over" "$(arm e)" "armed: 30s"
[ "$bad" = 0 ] && echo "all good"; exit "$bad"
