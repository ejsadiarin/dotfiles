# Dotfiles

- **Push finished commits to `origin main` without asking** (owner, 2027-01-02), once what you changed is checked.
- This repository is public. Before a push, look through the diff for keys, passwords and private details.
- This repository is the one source: everything under `~` is a link to a file here. Edit it here, and add new links to `fast-install` and the Ansible roles.
- Rules for all agents live in `agents/AGENTS.md`. Keep them free of any one tool; what only Claude Code can do goes into `claude/`.
- Tests: `python3 agents/hooks/git-guard-test.py` and `bash skills/skills/handoff/test.sh`, after changing either.
