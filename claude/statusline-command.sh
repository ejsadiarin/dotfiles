#!/usr/bin/env bash
# Claude Code status line.
# Left: short model and effort (O5.6·med), context / 5-hour / weekly bars, then icons for prompt cache and handoff.
# Right: account name, current directory, git branch (* = uncommitted changes).
# In a linked worktree: the main repo's directory, and a tree icon before the branch.
# refreshInterval in settings.json keeps the countdowns moving while the session is idle.
# Usage segments are OSC 8 links to claude.ai's usage page (Ctrl/Cmd+click in most terminals).

input=$(cat)

# Lets the handoff hook know how full the context is.
printf '%s' "$input" | bash ~/.claude/skills/handoff/context-watch.sh record >/dev/null 2>&1

reset=$'\033[0m'
dim=$'\033[2m'
bold=$'\033[1m'
track=$'\033[90m'
red=$'\033[31m'
yellow=$'\033[33m'
green=$'\033[32m'
# Nerd Font icons, as UTF-8 bytes so they survive editors and old bash
icon_cache=$'\xef\x83\xa7'   # f0e7 bolt: cache is warm
icon_cold=$'\xef\x8b\x9c'    # f2dc snowflake: cache expired
icon_handoff=$'\xef\x81\xa4' # f064 share arrow: handoff point is near
icon_worktree=$'\xef\x86\xbb' # f1bb tree: in a linked git worktree
link_open=$'\033]8;;https://claude.ai/settings/usage\033\\'
link_close=$'\033]8;;\033\\'

# Symbols. A terminal can't be asked which font it uses, so go by its type: the Linux console (TERM=linux,
# which ssh passes along) can't show these icons. Inside tmux, TERM is tmux's own, so ask it for the real one.
# Icons are the default. In a local session, no installed Nerd Font also means plain text, except in terminals
# that bundle the icons; over SSH the fonts here say nothing about the screen, so that check is skipped.
# STATUSLINE_ICONS=0 forces plain text (e.g. a terminal without a Nerd Font), STATUSLINE_ICONS=1 forces icons.
sep="│" dot="·" line_used="━" line_left="━" reset_mark="↻" ellipsis="…" none="—"
if [ -z "${STATUSLINE_ICONS:-}" ]; then
  term="${TERM:-}" ssh="${SSH_CONNECTION:-}"
  if [ -n "${TMUX:-}" ]; then # tmux updates its SSH_CONNECTION on every attach
    term=$(tmux display-message -p '#{client_termname}' 2>/dev/null)
    ssh=$(tmux show-environment SSH_CONNECTION 2>/dev/null | grep '=')
  fi
  STATUSLINE_ICONS=1
  case "$term" in
    linux | dumb) STATUSLINE_ICONS=0 ;;
    "" | *ghostty* | *kitty* | *wezterm*) ;;
    *) if [ -z "$ssh" ] && command -v fc-list >/dev/null; then
         [[ "$(fc-list : family 2>/dev/null)" == *"Nerd Font"* ]] || STATUSLINE_ICONS=0
       fi ;;
  esac
fi
if [ "$STATUSLINE_ICONS" = "0" ]; then
  icon_cache="cache" icon_cold="cache cold" icon_handoff="handoff" icon_worktree="wt"
  sep="|" dot="/" line_used="=" line_left="-" reset_mark="reset " ellipsis=".." none="-"
  link_open="" link_close=""
fi

color_for() { # percent -> green / yellow / red
  if [ "$1" -ge 80 ]; then printf '\033[31m'
  elif [ "$1" -ge 50 ]; then printf '\033[33m'
  else printf '\033[32m'; fi
}

bar() { # percent width color -> one solid line: colored = used, gray = left
  local pct=$1 width=$2 color=$3 filled i used="" left=""
  filled=$(( (pct * width + 50) / 100 ))
  [ "$pct" -gt 0 ] && [ "$filled" -eq 0 ] && filled=1
  [ "$filled" -gt "$width" ] && filled=$width
  for ((i = 0; i < width; i++)); do
    if [ "$i" -lt "$filled" ]; then used+="$line_used"; else left+="$line_left"; fi
  done
  printf '%s' "${color}${used}${reset}${track}${left}${reset}"
}

# One jq pass: ctx% ctx_used ctx_size 5h% 5h_left 7d% 7d_left model effort cache_secs cache_ttl used_raw size_raw session cwd (missing fields = "-")
IFS=$'\t' read -r ctx_pct ctx_used ctx_size h5_pct h5_left d7_pct d7_left model effort cache_secs cache_ttl used_raw size_raw session cwd < <(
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
        pct(.rate_limits.seven_day.used_percentage), left(.rate_limits.seven_day.resets_at),
        ((.model.display_name // "-") | sub(" *\\(.*\\)$"; "")), (.effort.level // "-"),
        (if .prompt_cache.expires_at == null then "-" else (.prompt_cache.expires_at - now | floor) end), (.prompt_cache.ttl // "-"),
        ($used // 0), ($c.context_window_size // 0), (.session_id // "-"),
        (.workspace.current_dir // .cwd // "-") ]
    | @tsv' 2>/dev/null
)

out=""

# Model and effort
if [ -n "$model" ] && [ "$model" != "-" ]; then
  case "$model" in *" "[0-9]*) model="${model:0:1}${model##* }" ;; esac # Opus 5.6 -> O5.6
  case "$effort" in medium) effort=med ;; xhigh) effort=xhi ;; esac
  out+="$model"
  [ "$effort" != "-" ] && out+="${dim}${dot}${effort}${reset}"
  out+="  ${dim}${sep}${reset}  "
fi

# Context window
if [ -n "$ctx_pct" ] && [ "$ctx_pct" != "-" ]; then
  c=$(color_for "$ctx_pct")
  out+="${dim}ctx${reset} $(bar "$ctx_pct" 10 "$c") ${bold}${ctx_pct}%${reset}"
  [ "$ctx_used" != "-" ] && [ "$ctx_size" != "-" ] && out+=" ${dim}${ctx_used}/${ctx_size}${reset}"
else
  out+="${dim}ctx ${none}${reset}"
fi

# Plan usage (claude.ai subscribers; appears after the first reply of a session)
usage=""
if [ -n "$h5_pct" ] && [ "$h5_pct" != "-" ]; then
  c=$(color_for "$h5_pct")
  usage+="${dim}5h${reset} $(bar "$h5_pct" 8 "$c") ${h5_pct}%"
  [ "$h5_left" != "-" ] && usage+=" ${dim}${reset_mark}${h5_left}${reset}"
fi
if [ -n "$d7_pct" ] && [ "$d7_pct" != "-" ]; then
  c=$(color_for "$d7_pct")
  [ -n "$usage" ] && usage+="  "
  usage+="${dim}wk${reset} $(bar "$d7_pct" 8 "$c") ${d7_pct}%"
  [ "$d7_left" != "-" ] && usage+=" ${dim}${reset_mark}${d7_left}${reset}"
fi
[ -n "$usage" ] && out+="  ${link_open}${usage}${link_close}"

alerts=""

# Handoff point, shown for the last 100k tokens before it. Same threshold as context-watch.sh check.
if [ "${used_raw:-0}" -gt 0 ] && [ "${size_raw:-0}" -gt 0 ]; then
  limit=$((size_raw * 80 / 100)); [ "$limit" -gt 500000 ] && limit=500000
  limit="${HANDOFF_AT:-$limit}"
  limit_file="$HOME/.claude/state/context/$session.limit"
  [ -f "$limit_file" ] && read -r limit < "$limit_file"
  to_go=$((limit - used_raw))
  if [ "$to_go" -le 0 ]; then alerts+="  ${red}${icon_handoff} now${reset}"
  elif [ "$to_go" -le 100000 ]; then alerts+="  ${yellow}${icon_handoff} $(( (to_go + 999) / 1000 ))k${reset}"; fi
fi

# Prompt cache: once cold, the next message re-processes the whole conversation
if [ -n "$cache_secs" ] && [ "$cache_secs" != "-" ]; then
  soon=600; [ "$cache_ttl" = "5m" ] && soon=60
  if [ "$cache_secs" -le 0 ]; then alerts+="  ${yellow}${icon_cold}${reset}"
  else
    if [ "$cache_secs" -lt 60 ]; then cache_left="<1m"; else cache_left="$((cache_secs / 60))m"; fi
    c=$dim; [ "$cache_secs" -le "$soon" ] && c=$yellow
    alerts+="  ${c}${icon_cache} ${cache_left}${reset}"
  fi
fi
[ -n "$alerts" ] && out+="  ${dim}${sep}${reset}${alerts}"

# Right side: account, then current directory and git branch at the far right.
# The email is read at runtime, so it is never in this repo. Only the part before the @ is shown.
email=$(jq -r '.oauthAccount.emailAddress // empty' "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" 2>/dev/null)
email=${email%%@*}
[ "$cwd" = "-" ] && cwd=""

git_info="" branch="" oid="" dirty="" worktree=""
if [ -n "$cwd" ]; then
  while IFS= read -r line; do
    case "$line" in
      "# branch.oid "*) oid=${line#"# branch.oid "} ;;
      "# branch.head "*) branch=${line#"# branch.head "} ;;
      "#"*) ;;
      *) dirty="*"; break ;;
    esac
  done < <(git --no-optional-locks -C "$cwd" status --porcelain=v2 --branch 2>/dev/null)
  [ "$branch" = "(detached)" ] && branch="@${oid:0:7}"
  [ "${#branch}" -gt 30 ] && branch="${branch:0:28}${ellipsis}"
  # A linked worktree has its own git dir; show the main repo's path instead (plus any subfolder)
  { IFS= read -r git_dir; IFS= read -r common_dir; IFS= read -r prefix; } < <(
    git -C "$cwd" rev-parse --path-format=absolute --git-dir --git-common-dir --show-prefix 2>/dev/null)
  if [ -n "$common_dir" ] && [ "$git_dir" != "$common_dir" ]; then
    worktree="${icon_worktree} "
    case "$common_dir" in
      */.git/modules/*) ;; # worktree of a submodule: no main folder to point at
      */.git | */.bare) cwd="${common_dir%/*}${prefix:+/${prefix%/}}" ;;
      *) cwd="${common_dir}${prefix:+/${prefix%/}}" ;;
    esac
  fi
  [ -n "$branch" ] && git_info=" ${green}${worktree}${reset}${dim}${branch}${reset}${yellow}${dirty}${reset}"
fi
case "$cwd" in
  "$HOME") cwd="~" ;;
  "$HOME"/*) cwd="~${cwd#"$HOME"}" ;;
esac

right_side() { # dir -> "name │ dir branch*"
  local r=""
  [ -n "$email" ] && r="${dim}${email}${reset}"
  [ -n "$email" ] && [ -n "$1" ] && r+="  ${dim}${sep}${reset}  "
  printf '%s' "$r$1${git_info}"
}

width() { # visible columns, ignoring colors and links
  local esc=$'\033' plain
  plain=$(printf '%s' "$1" | sed -e "s/${esc}\[[0-9;]*m//g" -e "s/${esc}]8;;[^${esc}]*${esc}\\\\//g")
  printf '%s' "${#plain}"
}

right=$(right_side "$cwd")
if [ -n "$right" ]; then
  cols=$(( ${COLUMNS:-80} - 4 )) # Claude Code sets COLUMNS and needs 4 for its own spacing
  left_w=$(width "$out")
  gap=$(( cols - left_w - $(width "$right") ))
  if [ "$gap" -lt 2 ] && [[ "$cwd" == */*/* ]]; then # tight: keep only the last folder
    short=$(right_side "${ellipsis}/${cwd##*/}")
    short_gap=$(( cols - left_w - $(width "$short") ))
    [ "$short_gap" -ge 2 ] && right=$short gap=$short_gap
  fi
  if [ "$gap" -ge 2 ]; then
    out+=$(printf '%*s' "$gap" "")$right
  else # still too narrow: right-align on a line of its own
    gap=$(( cols - $(width "$right") ))
    [ "$gap" -lt 0 ] && gap=0
    out+=$'\n'"${reset}$(printf '%*s' "$gap" "")$right"
  fi
fi

printf '%s' "$out"
