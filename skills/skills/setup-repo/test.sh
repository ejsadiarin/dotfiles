#!/usr/bin/env bash
# bash test.sh: everything happens in throwaway repositories.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export SETUP_REPO_STATE="$tmp/state" GIT_CONFIG_GLOBAL=/dev/null; bad=0
s() { bash "$here/setup.sh" "$@" 2>&1; }
is() { if [[ "$2" == *"$3"* ]] && { [ -n "$3" ] || [ -z "$2" ]; }; then echo "ok   $1"; else echo "FAIL $1: got '$2'"; bad=1; fi; }
repo() { mkdir -p "$tmp/$1"; cd "$tmp/$1" && git init -q -b main; }

mkdir "$tmp/plain"; cd "$tmp/plain"; is "no repository: says so" "$(s look)" "run git init"
repo empty; is "an empty repository can be looked at" "$(s look)" "code files: 0"
is "check wants AGENTS.md" "$(s check)" "no AGENTS.md"; is "tools, too" "$(s tools claude)" "write AGENTS.md first"
printf '# Demo\n\nA demo.\n' > AGENTS.md
is "claude gets a file" "$(s tools claude)" "wrote CLAUDE.md"; is "… that imports" "$(cat CLAUDE.md)" "@AGENTS.md"
is "gemini, too" "$(s tools gemini)$(cat GEMINI.md)" "@./AGENTS.md"
is "the others need none" "$(s tools codex cursor opencode grok)" "grok: reads AGENTS.md"; is "… and none is made" "$(ls | tr '\n' ' ')" "AGENTS.md CLAUDE.md GEMINI.md "
is "an unknown tool is named" "$(s tools abacus)" "abacus: unknown"
is "again: nothing changes" "$(s tools claude)" "imports AGENTS.md already"
echo "Only for Claude." >> CLAUDE.md; is "lines below the import are fine" "$(s check)" "all good"
echo "# Old rules" > CLAUDE.md; is "a file with its own text is left alone" "$(s tools claude)$(cat CLAUDE.md)" "# Old rules"; is "… and check says so" "$(s check)" "CLAUDE.md does not import"
cp AGENTS.md CLAUDE.md; is "a plain copy is not touched unasked" "$(s tools claude)" "is a copy"; is "… really" "$(cmp AGENTS.md CLAUDE.md && echo same)" "same"
is "… with a yes it becomes an import" "$(s tools claude --replace-copies)$(cat CLAUDE.md)" "@AGENTS.md"
before=$(cat AGENTS.md CLAUDE.md GEMINI.md | cksum); s tools claude gemini --replace-copies > /dev/null; s check > /dev/null; is "a second run changes nothing" "$(cat AGENTS.md CLAUDE.md GEMINI.md | cksum)" "$before"
is "look: no issue tracker" "$(s look)" "issues: not written down"; s skip issues > /dev/null; s skip issues > /dev/null
is "a no is remembered" "$(s look)" "left alone by the user: issues"; is "… once" "$(git config --get-all setup-repo.skip | wc -l | tr -d ' ')" "1"
printf '\n## Issues\nGitHub.\n' >> AGENTS.md; is "look: finds the tracker" "$(s look)" "issues: AGENTS.md"
rm CLAUDE.md; ln -s AGENTS.md CLAUDE.md; is "a link counts as an import" "$(s check)" "all good"

repo node; echo '{"scripts": {"test": "x"}}' > package.json; printf 'build:\n\ttrue\n' > Makefile; mkdir src; touch src/a.ts
printf '# <Project>\n\n`src/a.ts` `npm run test` `make build` `feat/x` `example.com/a` `src/*.ts` `~/b.md` `/etc/c.md`\n' > AGENTS.md; out=$(s check)
is "a forgotten placeholder" "$out" "still the template"; is "… is the only thing" "$(grep -c FIX <<< "$out")" "1"
printf '# Demo\n\n`src/gone.ts`, `npm run lint`, `make ship`\n' > AGENTS.md; out=$(s check)
is "a missing file" "$out" "names src/gone.ts"; is "a missing script" "$out" "script lint"; is "a missing target" "$out" "make ship"
git add -A; printf '# Demo\n\n`a.ts` and `other-repo/x.md`\n' > AGENTS.md; out=$(s check)
is "a file named without its folder is fine" "$(grep -c a.ts <<< "$out")" "0"; is "another repository's path is no error" "$out" "look AGENTS.md names other-repo/x.md"; is "… and passes" "$out" "all good"
echo dist > .gitignore; printf '# Demo\n\n`dist/app.js`\n' > AGENTS.md; is "generated files may be absent" "$(s check)" "all good"

hint() { jq -n --arg c "$PWD" '{cwd: $c}' | s hint; }
repo large; echo "# Demo" > AGENTS.md; for i in $(seq 99); do echo > "f$i.ts"; done; git add -A
is "99 code files: no hint" "$(hint)" ""; echo > f100.ts; git add -A
is "100: the session is told" "$(hint)" "100 code files"; is "… once" "$(hint)" ""; is "… and check notes it" "$(s check)" "suggest one"
git config setup-repo.skip map; is "no map wanted: check is quiet" "$(s check)" "all good"; rm -rf "$SETUP_REPO_STATE"; is "… and the hint" "$(hint)" ""
mkdir docs; echo '| `src/gone.ts` | x |' > docs/MODULE_MAP.md; is "a map with a deleted file" "$(s check)" "docs/MODULE_MAP.md names src/gone.ts"
repo other; for i in $(seq 100); do echo > "f$i.ts"; done; git add -A; is "no AGENTS.md: no hint" "$(hint)" ""
cd "$tmp/plain"; is "no repository: no hint" "$(hint)" ""
[ "$bad" = 0 ] && echo "all good"; exit "$bad"
