---
name: handoff
description: Write a complete handoff so a fresh session can continue this work without compacting, or stop cleanly before a usage limit. Use when the user types /handoff, asks for a handoff or a fresh session, or when the context-watch hook says the context has reached the handoff point (500k tokens) or a usage limit is nearly reached (5-hour at 95 %, weekly at 98 %).
argument-hint: "optional: what the next session should focus on"
---

# Handoff

Write one document that lets a new session, with none of this conversation, carry on as if it had been here. It replaces compacting.

There are two reasons, and they end differently. Write the reason in the first line of the file.

| Reason | How much to write | Afterwards |
| --- | --- | --- |
| **context**: the conversation is nearly full, or the user asked | everything below | continues by itself (step 4) |
| **usage limit**: the 5-hour limit is at 95 %, or the weekly one at 98 % | the short form, at once | continues by itself after the reset (step 4) |

**At a usage limit there is little left to spend**: a few requests, perhaps. Save first, write second, polish nothing:

The hook has already saved a bare handoff by script (`…-bare-….md`: git state, subagents, last messages), so yours needs only what a script cannot know: decisions, plans, what is unfinished and why. `path` gives you a file of your own.

1. In one go: commit work in progress in every worktree you touched, tell subagents to commit and stop (the hook has told them, too), stop your servers, loops and scheduled wake-ups, release locks.
2. Write the file with sections 1, 2, 4, 6, 7 and 10 in short; point to issues, commits and notes for the rest. Skip the second reading.
3. Notify the user if the tool can (push notification): saved, and when the limit resets (`context-watch.sh status`). Then arm the automatic continue (step 4): it waits for the reset.

## 1. Bring things to a safe stop

- Finish the step in hand. Start nothing new.
- Commit work in progress on its own branch when the user allows commits (`wip: …`). Never leave the only copy of work uncommitted without saying so.
- Subagents and background commands do not survive into a new session. For each one still running: let it finish if it is minutes away, otherwise ask it to commit and stop. Record what it was told to do and how far it got.

## 2. Check facts, don't recall them

Run these and use what they say: `git status`, `git worktree list`, `git log` per active branch against its remote, running background tasks, `gh issue list --state open` (if the repo uses GitHub issues), the live version if something is deployed. Where memory and a command disagree, the command wins.

## 3. Write the file

Get the path from `bash ~/dotfiles/skills/skills/handoff/context-watch.sh path` and write there. Sections, in this order; drop one only if it is truly empty:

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

Read the file once as if you knew nothing, and fix what would leave you guessing. If the project has a notes repository beside it (`<project>-notes/notes.sh`), run its `sync` once. Then, as the very last command, run `bash ~/dotfiles/skills/skills/handoff/auto-continue.sh arm`, unless the next step cannot start without an answer from the user, or they asked for the handoff only.

- It says `armed`: tell the user, in a few lines, the file path, and that this window clears itself and continues in half a minute; any message before that calls it off. Near a usage limit it names the reset instead: this window then clears itself and continues after it, if it stays open and the computer is awake.
- It says `not armed`, or you skipped it: tell them the file path, why, and to type `/clear` (or open a new session in the same project) and say "continue".

The new session is told where the handoff is. The user can switch this off and on: `auto-continue.sh off|on|status`. Paste the full text in chat only if they ask for it.

## Settings and other tools

- `HANDOFF_USAGE_AT` (unset: 95 for the 5-hour limit, 98 for any other): one percentage for all usage limits, 0 switches it off. For the 5-hour limit alone, `HANDOFF_NO_SUBAGENTS_AT` (85): no new subagents; `HANDOFF_SUBAGENTS_STOP_AT` (90): running ones commit and stop. `HANDOFF_AT` (500000): tokens of context.
- Only limits the account reports count. Without a 5-hour limit the weekly one takes its place, with the same three thresholds (85, 90, 95); pay by use is not watched.
- If a limit cuts the session off before any handoff, the bare one is used and the window continues after the reset all the same.
- `bash context-watch.sh status` shows what is known. `bash test.sh` checks the scripts.
- The scripts know no model. Claude Code feeds them from its status line (`record`) and its hooks: Stop and PostToolUse (`check`), PreToolUse on Agent and Workflow (`spawn`), StopFailure (`cut-off`) and SessionStart (`session-start`). Any other tool can do the same with the small JSON described at the top of `context-watch.sh`. Without hooks, run `status` before each large step and follow this skill when a threshold is reached; the automatic `/clear` is for Claude Code in tmux only.
