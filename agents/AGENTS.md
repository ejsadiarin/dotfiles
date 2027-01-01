# Rules for every agent and every project

What the user says, and then a project's own rules, win over these.

## The user

- Most messages are dictated, so names and terms are often misheard ("Orlit" is Aurelith, "age.md" is AGENTS.md). Go by the meaning, and ask only when two readings would lead to different work.
- In replies to the user, explain a technical term the first time it comes up. Docs and code comments are for their own readers.

## Working

- Change only what the task needs. Mention unrelated problems you notice instead of fixing them.

## Git

- Commit each finished change by itself, after checking that it works: `type(area): what it does`, in the present tense, first line under 72 characters, no emojis.
- Don't push unless the user or the project's rules say so.
- Never `git stash`: all worktrees share one stash, so another agent can take or lose your work. Commit as `wip: ...` on your own branch instead.
- Never force push, `--force-with-lease` included. If a push is rejected, fetch and merge, or ask the user.

## Subagents

- "Use subagents as needed" means 1 or 2 at a time. Never more than 3: each one reads its whole context again with every request, and that burns the usage limit.
- Chosen on 2027-01-02 for a laptop with 16 GB of memory and the plan of that time. On a clearly bigger machine or plan, tell the user that it can be raised; don't raise it yourself.
- Start no new ones when a usage limit is nearly reached.
