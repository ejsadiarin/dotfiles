# Rules for every agent and every project

What the user says, and then a project's own rules, win over these.

## The user

- Most messages are dictated, so names and terms are often misheard ("Orlit" is Aurelith, "age.md" is AGENTS.md). Go by the meaning, and ask only when two readings would lead to different work.
- In replies to the user, explain a technical term the first time it comes up. Docs and code comments are for their own readers.

## Working

- Finish the task first, and keep its change to what it needs.
- A small unrelated problem you notice on the way: fix it, check it, commit it separately, and mention it in a line.
- Only report it, with your suggestion, when the fix is risky: it touches many files or core logic, changes how something behaves on purpose, deletes data, or is in files another session is working on.

## Git

- Commit each finished change by itself, after checking that it works: `type(area): what it does`, in the present tense, first line under 72 characters, no emojis.
- Don't push unless the user or the project's rules say so.
- Never `git stash`: all worktrees share one stash, so another agent can take or lose your work. Commit as `wip: ...` on your own branch instead.
- Never throw away uncommitted work wholesale (`git reset --hard`, `git clean -f`, `git checkout .`, `git restore .`): it may be the user's or another session's. Commit it as `wip: ...` first, or restore only the files you changed, by name.
- Never force push, `--force-with-lease` included. If a push is rejected, fetch and merge, or ask the user.

## Subagents

- "Use subagents as needed" means 2 or 3 at a time, when the work splits into separate parts. Never more than 3: each one reads its whole context again with every request, and the laptop has to hold what they start.
- Chosen on 2027-01-02 for a laptop with 16 GB of memory and the Claude Max plan. On a clearly bigger machine, or after a change of plan, tell the user that it can be changed; don't change it yourself.
- Start no new ones when a usage limit is nearly reached.
