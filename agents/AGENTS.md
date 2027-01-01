# Rules for every agent and every project

What the user says, and then a project's own rules, win over these.

## Git

- Never `git stash`: all worktrees share one stash, so another agent can take or lose your work. Commit as `wip: ...` on your own branch instead.
- Never force push, `--force-with-lease` included. If a push is rejected, fetch and merge, or ask the user.

## Subagents

- "Use subagents as needed" means 1 or 2 at a time. Never more than 3: each one reads its whole context again with every request, and that burns the usage limit.
- Chosen on 2027-01-02 for a laptop with 16 GB of memory and the plan of that time. On a clearly bigger machine or plan, tell the user that it can be raised; don't raise it yourself.
- Start no new ones when a usage limit is nearly reached.
