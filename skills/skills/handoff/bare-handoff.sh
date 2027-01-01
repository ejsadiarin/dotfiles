#!/usr/bin/env bash
# Writes a handoff from facts alone (git, subagent records, the last messages), without a model and so without usage:
# something is there even when a usage limit cuts the session off before the agent writes its own.
#   bare-handoff.sh <file to write> <transcript> <folder of the session> <why>
# Called by context-watch.sh. Anything that is missing is left out; the file is replaced in one step.
set -uo pipefail
out=$1 transcript=${2:-} cwd=${3:-$PWD} why=${4:-}
[ -d "$cwd" ] || cwd=$PWD
git() { GIT_OPTIONAL_LOCKS=0 command git "$@"; } # never in the way of a git command of the agent

{
  cat <<EOF
# Bare handoff (usage limit)

Written by a script at $(date '+%Y-%m-%d %H:%M'), not by the agent: ${why:-no reason given}. Facts only, no plan and no decisions.

**Start here**: compare this with \`git status\` in the worktrees below, save uncommitted work first, then go on with what the user asked last. Subagents below may have been cut off: look at their branch before starting one again.

- Folder: $cwd
$(find "$(dirname "$out")" -name '20??-??-??-????.md' -mmin -60 2>/dev/null | sort | sed 's/^/- Written by an agent in the last hour, perhaps for this very work: /')
- Full conversation, to search but not to read whole: ${transcript:-unknown}

## What the user said last
EOF
  if [ -f "$transcript" ]; then
    grep '"kind":"human"' "$transcript" | jq -r 'select(.type == "user" and .origin.kind == "human") | .message.content
      | (if type == "array" then map(.text? // empty) | join("\n") else . end)
      | select(. != "") | .[0:2500] | split("\n") | map("> " + .) | join("\n") + "\n"' 2>/dev/null | tail -n 80
    printf '\n## What the agent said last\n\n'
    tail -n 400 "$transcript" | jq -rs '[.[] | select(.type == "assistant" and (.isApiErrorMessage | not) and (.isSidechain | not)) | .message.content[]? | select(.type == "text") | .text] | .[-3:][] | .[0:2000] | split("\n") | map("> " + .) | join("\n") + "\n"' 2>/dev/null

    printf '\n## Subagents of the last hour\n\n'
    find "${transcript%.jsonl}/subagents" -name '*.meta.json' 2>/dev/null | while read -r meta; do
      log="${meta%.meta.json}.jsonl"
      [ -n "$(find "$log" -mmin -60 2>/dev/null)" ] || continue
      jq -r --arg l "$log" '"- **\(.description // "no name")** (\(.agentType // "?"), \(.model // "same model")): " + (if .finished then "ended, perhaps cut off" else "was still running" end) + ". Its log: \($l)"' "$meta" 2>/dev/null
      head -n 5 "$log" | jq -rs '[.[] | select(.type == "user") | .message.content | if type == "array" then map(.text? // empty) | join("\n") else . end][0] // "" | .[0:1200] | split("\n") | map("  > " + .) | join("\n")' 2>/dev/null
    done
  fi

  if git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    printf '\n## Worktrees with uncommitted files or commits of the last day\n'
    git -C "$cwd" worktree list --porcelain | sed -n 's/^worktree //p' | while read -r tree; do
      dirty=$(git -C "$tree" status --porcelain 2>/dev/null)
      recent=$(git -C "$tree" log --since='24 hours ago' -n 5 --format='- `%h` %s (%cr)' 2>/dev/null)
      [ -n "$dirty$recent" ] || continue
      printf '\n### %s: %s\n\n' "$(git -C "$tree" branch --show-current 2>/dev/null | grep . || echo 'no branch')" "$tree"
      ahead=$(git -C "$tree" rev-list --count '@{upstream}..HEAD' 2>/dev/null) && echo "Not pushed: $ahead commits" || echo "No upstream branch"
      [ -z "$recent" ] || printf '\n%s\n' "$recent"
      [ -z "$dirty" ] || { printf '\nUncommitted (%s files):\n\n```\n' "$(printf '%s\n' "$dirty" | wc -l | tr -d ' ')"; printf '%s\n' "$dirty" | head -30; echo '```'; }
    done
  fi
} > "$out.$$" && mv "$out.$$" "$out"
