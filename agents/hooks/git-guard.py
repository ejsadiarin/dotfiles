#!/usr/bin/env python3
"""Refuses git commands before an agent's shell runs them: changing the stash, force pushes, and throwing away unsaved
work (reset --hard, clean -f, checkout or restore of everything) while there is some.

For a hook that runs before a shell command. Claude Code sends {"cwd": "...", "tool_input": {"command": "..."}} on stdin; any other
tool can send the same, or the command as the only argument. Exit 2 with the reason on stderr refuses, 0 lets it pass.
It is a guard against slips, not a wall: a script that runs git itself is not seen. Checks: git-guard-test.py beside it.
"""
import json
import os
import re
import shlex
import subprocess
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
UNSAVED = (
    "This would throw away uncommitted work for good, and it may belong to the user or to another session. Commit it as "
    "'wip: ...' first, or restore only the files you changed yourself, by name."
)
UNKNOWN = "Cannot tell which repository this would clear. Write the folder out, without variables: git -C /full/path ..."
READ_ONLY = {"list", "show"}
EVERYTHING = {".", "./", ":/", "*"}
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


def has(folder, *args):
    """Whether git status lists anything there; a folder that is no repository has nothing to lose."""
    run = subprocess.run(["git", "-C", folder, "status", "--porcelain", *args], capture_output=True, text=True,
                         env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"})
    return run.returncode == 0 and bool(run.stdout.strip())


def short(args, letter):
    return any(re.match(rf"^-[a-zA-Z]*{letter}", a) for a in args)


def drops_work(verb, args, folder):
    """The reason if the command clears everything while something is unsaved. Single files by name may be restored."""
    untracked = []
    if verb == "reset":
        hit = "--hard" in args
    elif verb == "clean":
        names = [a for a in args if not a.startswith("-")]
        hit = ("--force" in args or short(args, "f")) and not ("--dry-run" in args or short(args, "n"))
        hit = hit and (not names or bool(EVERYTHING & set(names)))
        untracked = ["--ignored"] if short(args, "[xX]") else ["--untracked-files=normal"]
    elif verb in ("checkout", "switch"):
        hit = "--force" in args or "--discard-changes" in args or short(args, "f")
        hit = hit or (verb == "checkout" and bool(EVERYTHING & set(args)))
    elif verb == "restore":
        staged_only = ("--staged" in args or short(args, "S")) and not ("--worktree" in args or short(args, "W"))
        hit = bool(EVERYTHING & set(args)) and not staged_only
    else:
        hit = False
    if not hit:
        return None
    if folder is None:
        return UNKNOWN
    if verb == "clean":
        run = subprocess.run(["git", "-C", folder, "status", "--porcelain", *untracked], capture_output=True, text=True,
                             env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"})
        return UNSAVED if re.search(r"^(\?\?|!!)", run.stdout, re.M) else None
    return UNSAVED if has(folder, "--untracked-files=no") else None


def inside(folder, path):
    """The folder after going to path, or None when that cannot be known from the text."""
    path = os.path.expandvars(os.path.expanduser(path))
    if "$" in path or path == "-" or (folder is None and not os.path.isabs(path)):
        return None
    return os.path.normpath(os.path.join(folder or "/", path))


def refuse(words, folder):
    while words and (words[0] in WRAPPERS or re.match(r"^[A-Za-z_]\w*=", words[0])):
        words = words[1:]
    if not words:
        return None
    name = words[0].rsplit("/", 1)[-1]
    if name in SHELLS or name == "eval":
        for word in words[1:]:
            if " " in word and (reason := check(word, folder)):
                return reason
        return None
    if name != "git":
        return None
    rest = words[1:]
    while rest and rest[0].startswith("-"):
        if rest[0] == "-C" and len(rest) > 1:
            folder = inside(folder, rest[1])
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
    return drops_work(verb, args, folder)


def check(text, folder=None):
    folder = folder or os.getcwd()
    text = without_heredocs(text)
    try:
        for words in commands(text):
            if words[0] in ("cd", "pushd"):
                folder = inside(folder, words[1] if len(words) > 1 else "~")
            elif reason := refuse(words, folder):
                return reason
        return None
    except ValueError:  # quotes that shlex cannot pair: look at each line by itself, roughly
        for line in re.split(r"[\n;&|]+", text):
            if reason := refuse(line.split(), folder):
                return reason
        return None


if __name__ == "__main__":
    sent = {"tool_input": {"command": sys.argv[1]}} if len(sys.argv) > 1 else json.load(sys.stdin)
    if reason := check((sent.get("tool_input") or {}).get("command") or "", sent.get("cwd")):
        print(reason, file=sys.stderr)
        sys.exit(2)
