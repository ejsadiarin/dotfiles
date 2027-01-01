#!/usr/bin/env bash
# After a finished handoff, types /clear and "continue" into this session's own tmux pane.
#   arm              (last step of the handoff skill) allow it once, for this session, pane and handoff
#   stopped <id> <transcript>   (Stop hook, through context-watch.sh) that turn is over: start the countdown
#   started <source> (SessionStart hook, through context-watch.sh) tell the countdown the new session is there
#   on | off | status | cancel
# Never with a usage limit nearly reached (context-watch.sh limited): then the user starts again after the reset.
# It types nothing unless the pane shows an idle Claude with an empty input line, and any message in the
# countdown calls it off. AUTO_CONTINUE_WAIT: seconds of countdown (30). AUTO_CONTINUE_MAX: times a day (0: no limit).
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state="$HOME/.claude/state/auto-continue"
mkdir -p "$state"
wait_s="${AUTO_CONTINUE_WAIT:-30}" max="${AUTO_CONTINUE_MAX:-0}"
pane="${TMUX_PANE:-}"
socket="${TMUX:-}"; socket="${socket%%,*}"
key="$(basename "${socket:-none}")-${pane#%}" # pane numbers repeat between tmux servers
count="$state/count-$(date +%F)"

log() { printf '%s pane %s: %s\n' "$(date '+%F %T')" "$pane" "$*" >> "$state/log"; }
stop() { log "stopped: $*"; tmux display-message -d 8000 -t "$pane" "Handoff: not clearing by itself ($*)" 2>/dev/null; exit 0; }
fresh() { [ -f "$1" ] && [ ! -f "$1.used" ] && [ -n "$(find "$1" -mmin -30)" ]; }
messages() { grep -c '"type":"user"' "$1" 2>/dev/null || true; }

# What stands in the input line; fails when the pane is no idle Claude prompt. Suggested text is dim and counts as empty.
typed() {
  local x y mode cmd line
  read -r x y mode cmd < <(tmux display-message -p -t "$pane" '#{cursor_x} #{cursor_y} #{pane_in_mode} #{pane_current_command}' 2>/dev/null) || return 1
  [ "$cmd" = claude ] && [ "$mode" = 0 ] || return 1
  tmux capture-pane -p -t "$pane" | grep -q 'esc to interrupt' && return 1
  line=$(tmux capture-pane -ep -t "$pane" -S "$y" -E "$y")
  line=$(printf '%s' "$line" | sed -E 's/\x1b\[([0-9;]*;)?2m[^\x1b]*//g; s/\x1b\[[0-9;:]*m//g; s/\xc2\xa0/ /g')
  case "$line" in '❯'*) ;; *) return 1 ;; esac
  line="${line#❯}"; line="${line#"${line%%[![:space:]]*}"}"
  printf '%s' "${line%"${line##*[![:space:]]}"}"
}
empty() { local t; t=$(typed) && [ -z "$t" ]; }
wait_empty() { local i; for ((i = 0; i < $1; i++)); do empty && return 0; sleep 1; done; return 1; }

say() { # types a line, checks that it stands there alone, sends it
  empty || return 1
  tmux send-keys -t "$pane" -l "$1"; sleep 1
  [ "$(typed)" = "$1" ] || return 1
  tmux send-keys -t "$pane" Enter
}

case "${1:-}" in
  arm)
    [ -n "$pane" ] || { echo "not armed: this session does not run in tmux; the user types /clear and continue"; exit 0; }
    [ ! -f "$state/off" ] || { echo "not armed: switched off by the user; they type /clear and continue"; exit 0; }
    [ "$max" -eq 0 ] || [ "$(cat "$count" 2>/dev/null || echo 0)" -lt "$max" ] || { echo "not armed: already $max times today; the user types /clear and continue"; exit 0; }
    if said=$(bash "$here/context-watch.sh" limited); then echo "not armed: usage limit ($said); the user types /clear and continue after the reset"; log "not armed: $said"; exit 0; fi
    [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || { echo "not armed: no session id"; exit 0; }
    latest=$(ls "$(dirname "$(bash "$here/context-watch.sh" path)")"/20??-??-??-????.md 2>/dev/null | sort | tail -1)
    fresh "${latest:-/none}" || { echo "not armed: no unused handoff from the last 30 minutes"; exit 0; }
    printf '%s\t%s\n' "$CLAUDE_CODE_SESSION_ID" "$latest" > "$state/$key.armed"
    log "armed for $latest"
    echo "armed: ${wait_s}s after this turn ends the pane types /clear and continue. Any message before that calls it off."
    ;;
  stopped)
    [ -n "$pane" ] && [ -f "$state/$key.armed" ] || exit 0
    IFS=$'\t' read -r id handoff < "$state/$key.armed"
    [ "$id" = "${2:-}" ] || exit 0
    rm -f "$state/$key.armed"
    setsid -f bash "$here/auto-continue.sh" run "$handoff" "${3:-}" "$id" </dev/null >/dev/null 2>&1
    ;;
  started)
    [ -n "$pane" ] && printf '%s\n' "${2:-}" > "$state/$key.started"
    ;;
  run)
    handoff=$2 transcript=$3 id=${4:-last-usage}
    sleep 2 # the turn's last lines are still being written
    before=$(messages "$transcript")
    tmux display-message -d "$((wait_s * 1000))" -t "$pane" "Handoff done: /clear and continue in ${wait_s}s. Type anything to stop it." 2>/dev/null
    for ((i = 0; i < wait_s; i++)); do
      sleep 1
      [ "$(messages "$transcript")" = "$before" ] || stop "a message came in"
      [ ! -f "$state/off" ] || stop "switched off"
      t=$(typed) && [ -n "$t" ] && stop "somebody is typing"
    done
    fresh "$handoff" || stop "the handoff is used or old"
    said=$(bash "$here/context-watch.sh" limited "$id") && stop "usage limit: $said"
    rm -f "$state/$key.started"
    say /clear || stop "the prompt is not free"
    for ((i = 0; i < 60; i++)); do [ -f "$state/$key.started" ] && break; sleep 1; done
    [ "$(cat "$state/$key.started" 2>/dev/null)" = clear ] || stop "no new session came up"
    wait_empty 20 || stop "the new prompt is not free"
    sleep 1
    fresh "$handoff" || stop "the handoff was taken up already"
    say continue || stop "could not type continue"
    echo $(($(cat "$count" 2>/dev/null || echo 0) + 1)) > "$count"
    find "$state" -name 'count-*' -mtime +7 -delete 2>/dev/null
    log "continued with $handoff"
    ;;
  on) rm -f "$state/off"; echo "on" ;;
  off) touch "$state/off"; echo "off" ;;
  cancel) rm -f "$state/$key.armed"; echo "cancelled" ;;
  status)
    [ -f "$state/off" ] && echo "off" || echo "on"
    echo "today: $(cat "$count" 2>/dev/null || echo 0)$([ "$max" -eq 0 ] || echo " of $max")"
    tail -5 "$state/log" 2>/dev/null
    ;;
  *) echo "usage: auto-continue.sh arm|cancel|on|off|status" >&2; exit 1 ;;
esac
exit 0
