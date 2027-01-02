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

claude a 1000 94.9 97.9;         is "under both limits: quiet" "$(hook a Stop)" ""
claude a 1000 95 50; out=$(hook a PostToolUse)
is "5-hour limit at 95 %" "$out" "5-hour limit at 95 %"; is "… tells the reason" "$out" 'usage limit'
is "… asked once in a window" "$(hook a Stop)" ""
claude a 1000 96.4 50 $((later + 1)); is "… also when the reset wanders by a second" "$(hook a Stop)" ""
claude a 1000 95 50 $((later + 18000)); is "… again in the next window" "$(hook a Stop)" '"decision": "block"'
claude b 1000 - 95;              is "no 5-hour limit: the weekly one takes its place" "$(hook b Stop)" "weekly limit at 95 %"
claude w 1000 - 90;              is "… for subagents, too" "$(hook w PostToolUse helper)" "weekly limit at 90 %"
claude n 1000 10 95;             is "the weekly limit at 95 %: still quiet" "$(hook n Stop)" ""
claude o 1000 10 98;             is "… and asks at 98 %" "$(hook o Stop)" "weekly limit at 98 %"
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
claude p 1 1 91;                 is "… counts for every limit" "$(hook p Stop)" "weekly limit at 91 %"
HANDOFF_USAGE_AT=0;              claude k 1 99 99; is "switched off" "$(hook k Stop)" ""; unset HANDOFF_USAGE_AT
jq -n --arg t "$(date -u -d "@$later" +%FT%TZ)" '{session_id: "l", context: {used: 5, size: 200000}, limits: [{name: "monthly", percent: 99, resets_at: $t}]}' | w record
is "another tool's own limits" "$(hook l Stop)" "monthly limit at 99 %"
out=$(jq -n '{cwd: "/", source: "startup", session_id: "m"}' | w session-start); is "a session opened at the limit is told" "$out" "nearly gone"
jq -n --argjson r "$later" '{session_id: "m", context: {used: 5, size: 200000}, limits: [{name: "monthly", percent: 99, resets_at: $r}]}' | w record
is "… and not asked for a handoff again" "$(hook m Stop)" ""

# New subagents, and the earlier threshold for running ones.
spawn() { jq -n --arg id "$1" '{session_id: $id, hook_event_name: "PreToolUse", tool_name: "Agent"}' | w spawn; }
claude q 1000 84.9 97;           is "new subagents under 85 %" "$(spawn q)" ""
claude q 1000 85 10; out=$(spawn q); is "… refused from 85 %" "$out" '"permissionDecision": "deny"'; is "… with the reason" "$out" "5-hour limit at 85 %"
claude r 1000 10 90;             is "… not for the weekly limit at 90 %" "$(spawn r)" ""
claude x 1000 - 85;              is "… but it is at 85 % without a 5-hour limit" "$(spawn x)" "weekly limit at 85 %"
claude r 1000 10 98;             is "… but at 98 %" "$(spawn r)" "weekly limit at 98 %"
claude s 1000 90 10;             is "a running subagent stops at 90 %" "$(hook s PostToolUse helper)" "commit your work"
is "… the session goes on" "$(hook s PostToolUse)" ""
is "switched off for subagents, too" "$(HANDOFF_USAGE_AT=0 spawn q)" ""

# The bare handoff.
repo="$HOME/repo"; t="$HOME/t.jsonl"; mkdir -p "$repo" "$HOME/t/subagents"
git init -q -b main "$repo"; git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "first step"; echo x > "$repo/unsaved.txt"
jq -nc '{type: "user", origin: {kind: "human"}, message: {content: "build the bridge"}}, {type: "assistant", message: {content: [{type: "text", text: "laying stones"}]}}' > "$t"
jq -nc '{description: "Bridge helper", agentType: "general-purpose"}' > "$HOME/t/subagents/agent-1.meta.json"
jq -nc '{type: "user", message: {content: "carry the stones"}}' > "$HOME/t/subagents/agent-1.jsonl"
at() { jq -n --arg id "$1" --arg e "$2" --arg t "$t" --arg c "$repo" '{session_id: $id, hook_event_name: $e, transcript_path: $t, cwd: $c}' | w "$3"; }
claude u 1000 95 10; at u PostToolUse check > /dev/null
b=$(ls "$HOME"/.claude/handoffs/*repo/*-bare-u.md); out=$(cat "$b")
is "a bare handoff is saved at the limit" "$out" "Bare handoff"; is "… the user's words" "$out" "> build the bridge"; is "… the agent's" "$out" "> laying stones"
is "… the running subagent" "$out" "Bridge helper"; is "… and its task" "$out" "carry the stones"
is "… the last commit" "$out" "first step"; is "… the uncommitted file" "$out" "unsaved.txt"
echo y > "$repo/later.txt"; at u StopFailure cut-off; is "a cut-off brings it up to date" "$(cat "$b")" "later.txt"
is "… in the same file" "$(ls "$HOME"/.claude/handoffs/*repo/ | wc -l | tr -d ' ')" "1"
new() { jq -n --arg c "$repo" '{cwd: $c, source: "startup", session_id: "v"}' | w session-start; }
is "the next session is told of it" "$(new)" "$b"
echo full > "${b%-bare-u.md}.md"; is "… but a real one of the same minute wins" "$(new)" "${b%-bare-u.md}.md"
d=$(dirname "$b"); rm -f "$d"/*; touch "$d/2027-01-02-0653.md" "$d/2027-01-02-0654-bare-u.md"
is "… and one from just before the bare one" "$(new)" "2027-01-02-0653.md"; touch "$d/2027-01-02-0653.md.used"
is "… when that is used, the bare one is not offered" "$(new | grep -c handoff)" "0"
touch "$d/2027-01-02-0730-bare-u.md"; is "… but a later stop is its own" "$(new)" "0730-bare-u.md"; rm -f "$d"/*

# The automatic continue.
touch "$(w path)"
arm() { TMUX_PANE=%9 TMUX=/tmp/none,1,1 CLAUDE_CODE_SESSION_ID=$1 bash "$here/auto-continue.sh" arm; }
is "after a full context it goes on by itself" "$(arm f)" "armed: 30s"
is "at a usage limit it waits for the reset" "$(arm g)" "armed: after the usage limit resets"
is "… also with a context handoff at the limit" "$(arm h)" "armed: after the usage limit resets"
claude y 1000 70 99 $((later + 9)); is "the reset of the limit that is reached" "$(w reset y)" "$((later + 9))"
claude z 1000 70 20; is "a limit that only the error names" "$(w reset z "You've hit your 5-hour limit")" "$later"
is "an ordinary rate limit is none" "$(w reset z "API Error: Rate limit reached")" ""
is "… but it does once the window is over" "$(arm e)" "armed: 30s"

# The last step of a handoff runs the notes' sync, and may still stand there when it arms.
git init -q "$HOME/game"; git init -q "$HOME/game-notes"; git init -q "$HOME/lone-notes"
is "the notes beside a project count as the project" "$(cd "$HOME/game-notes" && w path)" "-game/20"
is "… notes of no project stay their own" "$(cd "$HOME/lone-notes" && w path)" "-lone-notes/20"

# The whole way in a real tmux, with a stand-in for Claude: cut off, wait for the reset, /clear, continue.
if command -v tmux >/dev/null; then
  mkdir "$HOME/bin"; cp "$(command -v bash)" "$HOME/bin/claude"
  cat > "$HOME/fake.sh" <<'E'
hooks() { jq -n --arg t "$T" --arg c "$REPO" --arg e "$1" --arg i "$2" '{session_id: $i, hook_event_name: $e, source: "clear", transcript_path: $t, cwd: $c, last_assistant_message: "You\u0027ve hit your 5-hour limit"}' | bash "$W" "$3"; }
hooks StopFailure "$ID" cut-off
[ -z "${MENU:-}" ] || { printf 'Stop and wait for limit to reset\n'; IFS= read -rsn1 k; printf '%q\n' "$k" >> "$OUT"; clear; }
while IFS= read -rep '❯ ' line; do echo "$line" >> "$OUT"; clear; [ "$line" != /clear ] || hooks SessionStart new session-start >> "$OUT"; done
E
  tm() { env -u TMUX -u TMUX_PANE tmux -S "$HOME/tmux" -f /dev/null "$@"; }
  fake() { # session, menu or nothing; all in one project and at the same time
    jq -n --arg id "$1" --argjson r $(($(date +%s) + 3)) '{session_id: $id, limits: [{name: "5-hour", percent: 99, resets_at: $r}]}' | w record
    : > "$HOME/$1.out"; cp "$t" "$HOME/$1.jsonl"
    tm new-session -d -s "$1" -x 150 -y 30 "env HOME='$HOME' HANDOFF_STATE='$HANDOFF_STATE' AUTO_CONTINUE_WAIT=2 AUTO_CONTINUE_GRACE=1 AUTO_CONTINUE_POLL=1 T='$HOME/$1.jsonl' REPO='$repo' W='$here/context-watch.sh' ID=$1 OUT='$HOME/$1.out' MENU='${2:-}' '$HOME/bin/claude' '$HOME/fake.sh'"
  }
  rm -f "$HOME"/.claude/handoffs/*repo/*
  fake aa; fake bb menu; fake cc; sleep 1
  jq -nc '{type: "user", origin: {kind: "human"}, message: {content: "wait, I am here"}}' >> "$HOME/cc.jsonl"
  for _ in $(seq 60); do grep -q '^continue$' "$HOME/aa.out" && grep -q '^continue$' "$HOME/bb.out" && break; sleep 0.5; done
  out=$(cat "$HOME/aa.out"); is "cut off: clears after the reset" "$out" "/clear"; is "… the new session gets this pane's handoff" "$out" "-bare-aa.md"; is "… and continues" "$out" $'\ncontinue'
  out=$(cat "$HOME/bb.out"); is "the menu at the limit is closed first" "$out" $'\ncontinue'; is "… and another session gets its own handoff" "$out" "-bare-bb.md"
  is "a message of the user calls it off" "$(cat "$HOME/cc.out")" ""; is "… for that reason" "$(cat "$HOME/.claude/state/auto-continue/log")" "a message came in"
  tm kill-server
fi
[ "$bad" = 0 ] && echo "all good"; exit "$bad"
