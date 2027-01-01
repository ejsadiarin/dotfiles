#!/usr/bin/env python3
"""Refuses two git commands before an agent's shell runs them: changing the stash, and force pushes.

For a hook that runs before a shell command. Claude Code sends {"tool_input": {"command": "..."}} on stdin; any other
tool can send the same, or the command as the only argument. Exit 2 with the reason on stderr refuses, 0 lets it pass.
It is a guard against slips, not a wall: a script that runs git itself is not seen. Checks: git-guard-test.py beside it.
"""
import json
import re
import shlex
import sys

STASH = (
    "git stash is not allowed here: all worktrees of a repository share one stash, so another agent can take or lose "
    "your work. Commit it on your own branch instead: git add -A && git commit -m 'wip: ...'. Listing (git stash list, "
    "show) is fine. Only the user stashes."
)
FORCE = (
    "Force pushes are not allowed, --force-with-lease included: they can erase commits on the remote. Push normally; "
    "if that is rejected, git fetch and merge, or ask the user to push it."
)
READ_ONLY = {"list", "show"}
WRAPPERS = {"command", "env", "sudo", "time", "nohup", "exec", "then", "do", "else", "if", "while", "until", "!", "{"}
SHELLS = {"sh", "bash", "zsh", "dash"}
WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}
PUSH_WITH_VALUE = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}


def without_heredocs(text):
    """Text handed to a command is no command, unless a shell reads it."""
    out, lines = [], iter(text.split("\n"))
    for line in lines:
        out.append(line)
        found = re.search(r"<<-?\s*(['\"]?)([A-Za-z_][\w.]*)\1", line)
        if not found or re.search(r"\b(ba|z|da)?sh\b[^|;&]*<<", line):
            continue
        for body in lines:
            if body.strip() == found.group(2):
                break
    return "\n".join(out)


def commands(text):
    """The simple commands of a shell line, each as its words."""
    lexer = shlex.shlex(text.replace("\\\n", " "), posix=True, punctuation_chars=";&|()\n`")
    lexer.whitespace = " \t\r"
    lexer.commenters = ""
    words = []
    for token in lexer:
        if token and set(token) <= set(";&|()\n`"):
            if words:
                yield words
            words = []
        else:
            words.append(token)
    if words:
        yield words


def refuse(words):
    while words and (words[0] in WRAPPERS or re.match(r"^[A-Za-z_]\w*=", words[0])):
        words = words[1:]
    if not words:
        return None
    name = words[0].rsplit("/", 1)[-1]
    if name in SHELLS or name == "eval":
        for word in words[1:]:
            if " " in word and (reason := check(word)):
                return reason
        return None
    if name != "git":
        return None
    rest = words[1:]
    while rest and rest[0].startswith("-"):
        rest = rest[2:] if rest[0] in WITH_VALUE else rest[1:]
    if not rest:
        return None
    verb, args = rest[0], rest[1:]
    if verb == "stash" and not (args and args[0] in READ_ONLY) and not {"-h", "--help"} & set(args):
        return STASH
    if verb == "push":
        skip = False
        for arg in args:
            if skip:
                skip = False
            elif arg in PUSH_WITH_VALUE:
                skip = True
            elif arg.startswith("--force") or arg == "--mirror" or arg.startswith("+") or re.match(r"^-[a-zA-Z]*f", arg):
                return FORCE
    return None


def check(text):
    text = without_heredocs(text)
    try:
        return next(filter(None, map(refuse, commands(text))), None)
    except ValueError:  # quotes that shlex cannot pair: look at each line by itself, roughly
        for line in re.split(r"[\n;&|]+", text):
            if reason := refuse(line.split()):
                return reason
        return None


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else (json.load(sys.stdin).get("tool_input") or {}).get("command") or ""
    if reason := check(command):
        print(reason, file=sys.stderr)
        sys.exit(2)
