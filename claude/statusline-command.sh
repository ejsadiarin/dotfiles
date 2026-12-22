#!/usr/bin/env bash
# Claude Code status line: context window bar + 5-hour and weekly plan usage.
# Usage segments are OSC 8 links to claude.ai's usage page (Ctrl/Cmd+click in most terminals).

input=$(cat)

# Lets the handoff hook know how full the context is.
printf '%s' "$input" | bash ~/.claude/skills/handoff/context-watch.sh record >/dev/null 2>&1

reset=$'\033[0m'
dim=$'\033[2m'
bold=$'\033[1m'
link_open=$'\033]8;;https://claude.ai/settings/usage\033\\'
link_close=$'\033]8;;\033\\'

color_for() { # percent -> green / yellow / red
  if [ "$1" -ge 80 ]; then printf '\033[31m'
  elif [ "$1" -ge 50 ]; then printf '\033[33m'
  else printf '\033[32m'; fi
}

bar() { # percent width -> ▰▰▰▱▱
  local pct=$1 width=$2 filled i out=""
  filled=$(( (pct * width + 50) / 100 ))
  [ "$filled" -gt "$width" ] && filled=$width
  for ((i = 0; i < width; i++)); do
    if [ "$i" -lt "$filled" ]; then out+="▰"; else out+="▱"; fi
  done
  printf '%s' "$out"
}

# One jq pass: ctx% ctx_used ctx_size 5h% 5h_left 7d% 7d_left (missing fields = "-")
IFS=$'\t' read -r ctx_pct ctx_used ctx_size h5_pct h5_left d7_pct d7_left < <(
  printf '%s' "$input" | jq -r '
    def left(t):
      if t == null then "-" else
        ((if (t | type) == "number" then t else (t | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601) end) - now) as $s
        | if $s <= 0 then "now"
          elif $s >= 86400 then "\(($s / 86400) | floor)d\((($s % 86400) / 3600) | floor)h"
          elif $s >= 3600 then "\(($s / 3600) | floor)h\((($s % 3600) / 60) | floor)m"
          else "\(($s / 60) | floor)m" end
      end;
    def pct(x): if x == null then "-" else (x | round | tostring) end;
    def tok(x): if x == null then "-" elif x >= 1000000 then "\((x / 100000 | round) / 10)M" elif x >= 1000 then "\((x / 1000) | round)k" else (x | tostring) end;
    (.context_window // {}) as $c
    | ($c.current_usage // {}) as $u
    | (if $u == {} then null else (($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0) + ($u.cache_read_input_tokens // 0)) end) as $used
    | [ pct($c.used_percentage), tok($used), tok($c.context_window_size),
        pct(.rate_limits.five_hour.used_percentage), left(.rate_limits.five_hour.resets_at),
        pct(.rate_limits.seven_day.used_percentage), left(.rate_limits.seven_day.resets_at) ]
    | @tsv' 2>/dev/null
)

out=""

# Context window
if [ -n "$ctx_pct" ] && [ "$ctx_pct" != "-" ]; then
  c=$(color_for "$ctx_pct")
  out+="${dim}ctx${reset} ${c}$(bar "$ctx_pct" 10)${reset} ${bold}${ctx_pct}%${reset}"
  [ "$ctx_used" != "-" ] && [ "$ctx_size" != "-" ] && out+=" ${dim}${ctx_used}/${ctx_size}${reset}"
else
  out+="${dim}ctx —${reset}"
fi

# Plan usage (claude.ai subscribers; appears after the first reply of a session)
usage=""
if [ -n "$h5_pct" ] && [ "$h5_pct" != "-" ]; then
  c=$(color_for "$h5_pct")
  usage+="${dim}5h${reset} ${c}$(bar "$h5_pct" 5)${reset} ${h5_pct}%"
  [ "$h5_left" != "-" ] && usage+=" ${dim}↻${h5_left}${reset}"
fi
if [ -n "$d7_pct" ] && [ "$d7_pct" != "-" ]; then
  c=$(color_for "$d7_pct")
  [ -n "$usage" ] && usage+="  "
  usage+="${dim}wk${reset} ${c}$(bar "$d7_pct" 5)${reset} ${d7_pct}%"
  [ "$d7_left" != "-" ] && usage+=" ${dim}↻${d7_left}${reset}"
fi
[ -n "$usage" ] && out+="  ${dim}│${reset}  ${link_open}${usage}${link_close}"

printf '%s' "$out"
