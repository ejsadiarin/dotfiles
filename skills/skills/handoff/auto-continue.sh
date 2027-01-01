#!/usr/bin/env bash
# After a finished handoff, types /clear and "continue" into this session's own tmux pane.
#   arm              (last step of the handoff skill) allow it once, for this session, pane and handoff. Near a usage
#                    limit it waits for the reset first, 5-hour or weekly, whichever comes last
#   cut-off <id> <transcript> <handoff> <reset>   (StopFailure hook, through context-watch.sh) a usage limit ended the
#                    turn: wait for the reset without being armed
#   stopped <id> <transcript>   (Stop hook, through context-watch.sh) that turn is over: start the countdown
#   started <source> (SessionStart hook, through context-watch.sh) tell the countdown the new session is there
#   next <source>    (SessionStart hook, through context-watch.sh) print the handoff this pane was cleared for
#   on | off | status | cancel
# The wait ends with the pane, a reboot, a message of the user or a new session in the pane; the handoff then still waits.
# Claude Code's own autoContinueAtUsageLimit is off: it would go on with the full old conversation, and not at all under
# Remote Control.
# It types nothing unless the pane shows an idle Claude with an empty input line, and any message in the
# countdown calls it off. AUTO_CONTINUE_WAIT: seconds of countdown (30). AUTO_CONTINUE_MAX: times a day (0: no limit).
# AUTO_CONTINUE_GRACE: seconds after a reset (60). AUTO_CONTINUE_POLL: seconds between looks while waiting (30).
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state="$HOME/.claude/state/auto-continue"
mkdir -p "$state"
wait_s="${AUTO_CONTINUE_WAIT:-30}" max="${AUTO_CONTINUE_MAX:-0}" grace="${AUTO_CONTINUE_GRACE:-60}" poll="${AUTO_CONTINUE_POLL:-30}"
pane="${TMUX_PANE:-}"
socket="${TMUX:-}"; socket="${socket%%,*}"
key="$(basename "${socket:-none}")-${pane#%}" # pane numbers repeat between tmux servers
count="$state/count-$(date +%F)"

log() { printf '%s pane %s: %s\n' "$(date '+%F %T')" "$pane" "$*" >> "$state/log"; }
stop() { log "stopped: $*"; tmux display-message -d 8000 -t "$pane" "Handoff: not clearing by itself ($*)" 2>/dev/null; exit 0; }
unused() { [ -f "$1" ] && [ ! -f "$1.used" ]; }
mine() { [ "$(cat "$state/$key.waiting" 2>/dev/null)" = "$$ $1 $2" ]; } # a later wait of this pane replaces this one
said_by_user() { grep -c '"kind":"human"' "$1" 2>/dev/null || true; }
when() { date -d "@$1" '+%a %H:%M' 2>/dev/null || date -r "$1" '+%a %H:%M'; }
start() { setsid -f bash "$here/auto-continue.sh" run "$@" </dev/null >/dev/null 2>&1; }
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
    [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || { echo "not armed: no session id"; exit 0; }
    until=0
    if said=$(bash "$here/context-watch.sh" limited); then
      until=$(bash "$here/context-watch.sh" reset "$CLAUDE_CODE_SESSION_ID")
      [ -n "$until" ] || { echo "not armed: usage limit ($said) with an unknown reset; the user types /clear and continue after it"; exit 0; }
    fi
    latest=$(bash "$here/context-watch.sh" own "$CLAUDE_CODE_SESSION_ID")
    fresh "${latest:-/none}" || { echo "not armed: no unused handoff from the last 30 minutes"; exit 0; }
    printf '%s\t%s\t%s\n' "$CLAUDE_CODE_SESSION_ID" "$latest" "$until" > "$state/$key.armed"
    log "armed for $latest"
    [ "$until" = 0 ] || { echo "armed: after the usage limit resets ($(when "$until")) the pane types /clear and continue, if it is still open. Any message of the user before that calls it off."; exit 0; }
    echo "armed: ${wait_s}s after this turn ends the pane types /clear and continue. Any message before that calls it off."
    ;;
  stopped)
    [ -n "$pane" ] || exit 0
    if [ -f "$state/$key.waiting" ]; then # another session has taken the pane over
      read -r _ id _ < "$state/$key.waiting"; [ "$id" = "${2:-}" ] || rm -f "$state/$key.waiting"
    fi
    [ -f "$state/$key.armed" ] || exit 0
    IFS=$'\t' read -r id handoff until < "$state/$key.armed"
    [ "$id" = "${2:-}" ] || exit 0
    rm -f "$state/$key.armed"
    start "$handoff" "${3:-}" "$id" "${until:-0}"
    ;;
  cut-off)
    [ -n "$pane" ] && [ ! -f "$state/off" ] && [ -n "${5:-}" ] && unused "${4:-}" || exit 0
    [ "$max" -eq 0 ] || [ "$(cat "$count" 2>/dev/null || echo 0)" -lt "$max" ] || exit 0
    handoff=$4 # the session's bare one, unless it had finished and armed its own
    if [ -f "$state/$key.armed" ]; then
      IFS=$'\t' read -r id armed _ < "$state/$key.armed"; [ "$id" = "$2" ] && unused "$armed" && handoff=$armed
      rm -f "$state/$key.armed"
    fi
    start "$handoff" "$3" "$2" "$5"
    ;;
  next)
    [ -n "$pane" ] && [ -f "$state/$key.next" ] || exit 0
    [ "${2:-}" != clear ] || { next=$(cat "$state/$key.next"); unused "$next" && printf '%s\n' "$next"; }
    rm -f "$state/$key.next"
    ;;
  started)
    [ -n "$pane" ] && printf '%s\n' "${2:-}" > "$state/$key.started"
    ;;
  run)
    handoff=$2 transcript=$3 id=${4:-last-usage} until=${5:-0}
    if [ "$until" -gt 0 ]; then
      echo "$$ $id $until" > "$state/$key.waiting"; rm -f "$state/$key.started"
      log "waiting until $(when "$until") for $handoff"
      before=$(said_by_user "$transcript")
      tmux display-message -d 20000 -t "$pane" "Usage limit: /clear and continue after the reset ($(when "$until")). Any message calls it off." 2>/dev/null
      while left=$((until + grace - $(date +%s))); [ "$left" -gt 0 ]; do # by the clock, so a laptop may sleep meanwhile
        sleep $((left < poll ? left : poll))
        mine "$id" "$until" || exit 0
        why=""
        if [ -f "$state/off" ]; then why="switched off"
        elif [ -f "$state/$key.started" ]; then why="a new session was opened"
        elif [ "$(said_by_user "$transcript")" != "$before" ]; then why="a message came in"
        elif [ "$(tmux display-message -p -t "$pane" '#{pane_current_command}' 2>/dev/null)" != claude ]; then why="Claude was closed"; fi
        [ -z "$why" ] || { rm -f "$state/$key.waiting"; stop "$why"; }
      done
      mine "$id" "$until" || exit 0
      rm -f "$state/$key.waiting"
      unused "$handoff" || stop "the handoff was taken up already"
      touch "$handoff" # waited for, not old
      # The menu Claude Code opens at a limit stands in the way of the input line.
      tmux capture-pane -p -t "$pane" | grep -qE 'Stop and wait for limit to reset|Wait here, then continue' && { tmux send-keys -t "$pane" Escape; sleep 1; }
    fi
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
    printf '%s\n' "$handoff" > "$state/$key.next"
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
  cancel) rm -f "$state/$key.armed" "$state/$key.waiting"; echo "cancelled" ;;
  status)
    [ -f "$state/off" ] && echo "off" || echo "on"
    for f in "$state"/*.waiting; do
      [ -f "$f" ] && read -r pid _ until < "$f" && kill -0 "$pid" 2>/dev/null && echo "waiting for the reset $(when "$until"): pane %${f##*-}" | sed 's/\.waiting$//'
    done
    echo "today: $(cat "$count" 2>/dev/null || echo 0)$([ "$max" -eq 0 ] || echo " of $max")"
    tail -5 "$state/log" 2>/dev/null
    ;;
  *) echo "usage: auto-continue.sh arm|cancel|on|off|status (and for hooks: stopped|cut-off|started|next)" >&2; exit 1 ;;
esac
exit 0
