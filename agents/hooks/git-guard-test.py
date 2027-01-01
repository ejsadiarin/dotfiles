#!/usr/bin/env python3
"""python3 git-guard-test.py: what the guard refuses and what it lets pass."""
import importlib.util
import json
import pathlib
import subprocess
import sys

path = pathlib.Path(__file__).with_name("git-guard.py")
spec = importlib.util.spec_from_file_location("guard", path)
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)

STASH = [
    "git stash", "git stash push -m x", "git stash pop", "git stash drop", "git -C /a/b stash", "cd x && git stash -u",
    "git status; git stash", "git status\ngit stash", "FOO=1 git stash", "/usr/bin/git stash", "bash -c 'git stash pop'",
    "git -c user.name=x stash", "if true; then git stash; fi", "x=$(git stash create)", "echo it's; git stash",
    "bash <<EOF\ngit stash\nEOF", "git \\\n stash",
]
FORCE = [
    "git push -f", "git push --force", "git push --force origin main", "git push origin main --force-with-lease",
    "git push origin +main", "git push -uf origin x", "git push --mirror", "git add . && git commit -m x && git push -f",
    "git push --force-with-lease=main:abc origin main",
]
FINE = [
    "git stash list", "git stash show -p", "git push", "git push -u origin feature", "git push origin main --tags",
    "git commit -m 'never git stash or git push --force'", "echo 'git stash'", "grep -rn 'git stash' .", "git push --dry-run",
    "cat > a.md <<'EOF'\nnever run\ngit stash\nEOF", "git push origin fix-f", "git log --grep=stash", "rm -f x && git push",
    "git push --follow-tags", "git push -o ci.skip origin main", "git push origin --delete old", "git fetch --force", "",
]
bad = [(c, w) for cases, want in ((STASH, guard.STASH), (FORCE, guard.FORCE), (FINE, None)) for c in cases if (w := guard.check(c)) != want]
for command, got in bad:
    print("FAIL", repr(command), "->", got)
for command, code in (("git stash", 2), ("git status", 0)):  # as the hook calls it
    run = subprocess.run([sys.executable, path], input=json.dumps({"tool_input": {"command": command}}), text=True, capture_output=True)
    if run.returncode != code or bool(run.stderr) != (code == 2):
        bad.append(command)
        print("FAIL as a hook", command, run)
print("all good" if not bad else f"{len(bad)} failed", f"({len(STASH) + len(FORCE) + len(FINE) + 2} cases)")
sys.exit(bool(bad))
