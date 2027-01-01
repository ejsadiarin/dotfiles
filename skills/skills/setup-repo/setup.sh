#!/usr/bin/env bash
# The mechanical part of the setup-repo skill. Run it inside the repository.
#   look            what is there already
#   tools <name>…   add the file each tool needs (claude, gemini); the others read AGENTS.md themselves. A file that
#                   exists is never changed, except a plain copy of AGENTS.md with --replace-copies
#   skip <part>     the user wants this part left alone (issues, map, tools, …): remembered in this clone's Git config
#   check           named files and commands that don't exist, missing imports, an outdated module map. Exit 1 if any;
#                   "look" and "note" lines are for judgment and don't count
#   hint            (SessionStart hook, JSON on stdin) say once that a large repository has no module map
# MAP_AT: code files from which a module map pays (100). Tests: bash test.sh
set -uo pipefail
map_at="${MAP_AT:-100}"
code='\.(ts|tsx|js|jsx|mjs|py|go|rs|java|kt|rb|php|c|cc|cpp|h|hpp|cs|swift|lua|vue|svelte|dart|ex|scala|zig)$'
map=docs/MODULE_MAP.md
code_files() { git ls-files | grep -cE "$code"; }
list() { local f; for f in "$@"; do [ -e "$f" ] && printf '%s ' "$f"; done; }

if [ "${1:-}" = hint ]; then
  cwd=$(jq -r '.cwd // ""' 2>/dev/null); cd "${cwd:-.}" 2>/dev/null || exit 0
fi
root=$(git rev-parse --show-toplevel 2>/dev/null) || { [ "${1:-}" = hint ] && exit 0; echo "not a Git repository: run git init first"; exit 1; }
cd "$root" || exit 1

# Lines of a file that import AGENTS.md, as Claude Code and Gemini read them.
imports() { [ "$(readlink "$1" 2>/dev/null)" = AGENTS.md ] || grep -qE '^@(\./)?AGENTS\.md[[:space:]]*$' "$1"; }

# A path that exists, is generated, or is the end or a part of a tracked one (`Game.ts`, `vfx/arts/`).
named() { [ -e "$1" ] || git check-ignore -q "$1" 2>/dev/null || [[ "$tracked" == *"/${1%/}"[$'\n'/]* ]]; }

case "${1:-}" in
  look)
    echo "root: $root"
    echo "branch: $(git branch --show-current), commits: $(git rev-list --count HEAD 2>/dev/null || echo 0), uncommitted files: $(git status --porcelain | wc -l | tr -d ' ')"
    echo "remote: $(git remote get-url origin 2>/dev/null || echo none)"
    echo "tracked files: $(git ls-files | wc -l | tr -d ' '), code files: $(code_files)"
    echo "most common: $(git ls-files | grep -oE '\.[A-Za-z0-9]+$' | sort | uniq -c | sort -rn | head -5 | awk '{printf "%s %s  ", $2, $1}')"
    echo "manifests: $(list package.json pyproject.toml go.mod Cargo.toml Makefile justfile compose.yaml docker-compose.yml Dockerfile Gemfile composer.json pom.xml)"
    [ -f package.json ] && echo "scripts: $(jq -r '.scripts // {} | keys | join(" ")' package.json 2>/dev/null)"
    echo "rules files: $(list AGENTS.md CLAUDE.md GEMINI.md .cursor/rules .cursorrules .grok/rules .github/copilot-instructions.md)"
    echo "docs: $(list README.md docs CONTEXT.md GLOSSARY.md docs/adr docs/agents $map .scratch)"
    if [ -f AGENTS.md ]; then
      for f in CLAUDE.md GEMINI.md; do [ ! -e "$f" ] || { imports "$f" && echo "$f: imports AGENTS.md" || echo "$f: does not import AGENTS.md"; }; done
    fi
    echo "issues: $(where=$(grep -liE '^#+ .*issues?( tracker)?[[:space:]]*$' AGENTS.md CLAUDE.md docs/agents/issue-tracker.md 2>/dev/null | tr '\n' ' '); echo "${where:-not written down}")"
    echo "left alone by the user: $(git config --get-all setup-repo.skip | sort -u | tr '\n' ' ')"
    echo "checks: $(list .github/workflows .gitlab-ci.yml .githooks .husky .pre-commit-config.yaml)$(git config core.hooksPath)"
    ;;
  tools)
    shift; bad=0 replace=0
    for a in "$@"; do [ "$a" != --replace-copies ] || replace=1; done
    [ -f AGENTS.md ] || { echo "write AGENTS.md first"; exit 1; }
    for tool in "$@"; do
      case "$tool" in
        claude) file=CLAUDE.md line='@AGENTS.md' ;;
        gemini) file=GEMINI.md line='@./AGENTS.md' ;;
        codex | cursor | opencode | grok) echo "$tool: reads AGENTS.md, nothing to add"; continue ;;
        --replace-copies) continue ;;
        *) echo "$tool: unknown. Look up which file it reads; add one only if that is not AGENTS.md"; bad=1; continue ;;
      esac
      if [ ! -e "$file" ] && [ ! -L "$file" ]; then printf '%s\n' "$line" > "$file"; echo "$tool: wrote $file"
      elif imports "$file"; then echo "$tool: $file imports AGENTS.md already"
      elif cmp -s "$file" AGENTS.md && [ "$replace" = 0 ]; then
        echo "$tool: $file is a copy of AGENTS.md. With the user's yes, 'tools $tool --replace-copies' makes it an import"; bad=1
      elif cmp -s "$file" AGENTS.md; then printf '%s\n' "$line" > "$file"; echo "$tool: $file was a copy of AGENTS.md, now imports it"
      else echo "$tool: $file has text of its own and is left alone. Move what is general into AGENTS.md, put '$line' on its first line"; bad=1; fi
    done
    exit "$bad"
    ;;
  skip)
    [ -n "${2:-}" ] || { echo "skip what?"; exit 1; }
    git config --get-all setup-repo.skip 2>/dev/null | grep -qx "$2" || git config --add setup-repo.skip "$2"
    echo "left alone from now on: $2 (git config --unset-all setup-repo.skip forgets it)"
    ;;
  check)
    tracked=$(git ls-files | sed 's#^#/#')$'\n'; bad=0; fail() { echo "FIX  $*"; bad=1; }
    [ -f AGENTS.md ] || { echo "FIX  no AGENTS.md"; exit 1; }
    lines=$(wc -l < AGENTS.md); [ "$lines" -le 200 ] || echo "note AGENTS.md has $lines lines; over 200, agents follow it less well"
    for f in CLAUDE.md GEMINI.md; do [ ! -e "$f" ] || imports "$f" || fail "$f does not import AGENTS.md"; done
    for f in AGENTS.md CLAUDE.md GEMINI.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      # Placeholders of the template that were never filled in: a line that is nothing but <…>.
      grep -nE '^(# )?<[A-Z][^>]*>$' "$f" | while read -r hit; do echo "FIX  $f:$hit is still the template"; done | grep . && bad=1
      # Paths in backticks: with a slash or a file ending, no spaces, wildcards, variables or folders outside.
      while read -r p; do
        named "$p" && continue
        if [[ "$p" == */* ]] && [ -e "${p%%/*}" ]; then fail "$f names $p, which does not exist"
        else echo "look $f names $p: not in this repository. Right if it is elsewhere"; fi
      done < <(grep -oE '`[^` ]+`' "$f" | tr -d '`' | grep -E '^[A-Za-z0-9._][A-Za-z0-9._/-]*$' | grep -E '/|\.(md|json|ts|js|py|go|rs|sh|toml|ya?ml)$' | grep -vE '^[a-z0-9.-]+\.(com|org|net|io|dev)(/|$)|^(origin|feat|fix|docs|chore)/' | sort -u)
      if [ -f package.json ]; then
        while read -r s; do jq -e --arg s "$s" '.scripts[$s]' package.json >/dev/null 2>&1 || fail "$f names the script $s, which package.json does not have"
        done < <(grep -oE '(npm|pnpm|yarn|bun) run [A-Za-z0-9:_-]+' "$f" | awk '{print $3}' | sort -u)
      fi
      if [ -f Makefile ]; then
        while read -r t; do grep -qE "^([A-Za-z0-9_. -]+ )?$t( [A-Za-z0-9_. -]+)?:" Makefile || fail "$f names make $t, which the Makefile does not have"
        done < <(grep -oE '`make [A-Za-z0-9_-]+' "$f" | awk '{print $2}' | sort -u)
      fi
    done
    n=$(code_files)
    if [ -f "$map" ]; then
      while read -r p; do [ -e "$p" ] || fail "$map names $p, which does not exist"
      done < <(grep -oE '`[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+\.[a-z]+`' "$map" | tr -d '`' | sort -u)
    elif [ "$n" -ge "$map_at" ] && ! git config --get-all setup-repo.skip | grep -qx map; then echo "note $n code files and no $map: suggest one to the user"; fi
    [ "$bad" = 0 ] && echo "all good"
    exit "$bad"
    ;;
  hint)
    [ -f AGENTS.md ] && [ ! -f "$map" ] || exit 0
    ! git config --get-all setup-repo.skip | grep -qx map || exit 0
    state="${SETUP_REPO_STATE:-$HOME/.claude/state/setup-repo}"
    flag="$state/$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)" | tr -c 'A-Za-z0-9\n' '-')"
    [ ! -f "$flag" ] || exit 0
    n=$(code_files); [ "$n" -ge "$map_at" ] || exit 0
    mkdir -p "$state" && touch "$flag"
    echo "This repository has $n code files and no $map. At the end of your first answer, suggest one to the user in a single line (the setup-repo skill writes it). This is said only once."
    ;;
  *) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
