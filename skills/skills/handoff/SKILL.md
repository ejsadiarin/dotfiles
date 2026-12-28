---
name: handoff
description: Write a complete handoff so a fresh Claude Code session can continue this work without compacting. Use when the user types /handoff, asks for a handoff or a fresh session, or when the context-watch hook says the context has reached the handoff point (500k tokens).
argument-hint: "optional: what the next session should focus on"
---

# Handoff

Write one document that lets a new session, with none of this conversation, carry on as if it had been here. It replaces compacting.

## 1. Bring things to a safe stop

- Finish the step in hand. Start nothing new.
- Commit work in progress on its own branch when the user allows commits (`wip: …`). Never leave the only copy of work uncommitted without saying so.
- Subagents and background commands do not survive into a new session. For each one still running: let it finish if it is minutes away, otherwise ask it to commit and stop. Record what it was told to do and how far it got.

## 2. Check facts, don't recall them

Run these and use what they say: `git status`, `git worktree list`, `git log` per active branch against its remote, running background tasks, `gh issue list --state open` (if the repo uses GitHub issues), the live version if something is deployed. Where memory and a command disagree, the command wins.

## 3. Write the file

Get the path from `bash ~/.claude/skills/handoff/context-watch.sh path` and write there. Sections, in this order; drop one only if it is truly empty:

1. **Start here**: the very next action, in one or two sentences.
2. **What the user wants**: the vision of the project, and the current request in their own words. Quote exact wording for decisions and taste, since paraphrase loses it.
3. **Decisions made**: each with who decided and why, including ones that replaced earlier ones.
4. **Where everything is**: branches, worktrees, commits, what is pushed, what is deployed, key files.
5. **Done**: with how it was verified. Separate "checked" from "written but not checked".
6. **Left to do**: ordered. For each: the goal, the approach already chosen, what "done" means.
7. **Interrupted or failed**: subagents, background tasks and checks that did not finish or did not pass. Include the instructions a stopped subagent was given, so it can be started again.
8. **Open issues**: number, title and state, grouped into now / next / later.
9. **How to work here**: the user's preferences on models, subagents, updates, permissions; environment traps and their workarounds; commands that work.
10. **Waiting on the user**: open questions, and what they have approved in advance and under which condition.

Rules:
- Link to what is already written down (issues, docs, commits, memory files) and add only what they lack.
- Be honest about failures, guesses and anything skipped.
- No secrets, tokens or passwords. No private details the next session does not need.
- Usually 1,500 to 4,000 words. Long is fine, padding is not.

If arguments were given, put that focus in **Start here** and order **Left to do** by it.

## 4. Hand it over

Read the file once as if you knew nothing, and fix what would leave you guessing. If the project has a notes repository beside it (`<project>-notes/notes.sh`), run its `sync` once. Then, as the very last command, run `bash ~/.claude/skills/handoff/auto-continue.sh arm`, unless the next step cannot start without an answer from the user, or they asked for the handoff only.

- It says `armed`: tell the user, in a few lines, the file path, and that this window clears itself and continues in half a minute; any message before that calls it off.
- It says `not armed`, or you skipped it: tell them the file path, why, and to type `/clear` (or open a new session in the same project) and say "continue".

The new session is told where the handoff is. The user can switch this off and on: `auto-continue.sh off|on|status`. Paste the full text in chat only if they ask for it.
