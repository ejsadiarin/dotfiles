---
name: setup-repo
description: Set up a repository for working with agents: AGENTS.md, a file for each tool that needs one, and where issues go. Use when the user starts a new project, asks to set up a repository or its rules, or wants an existing one brought up to date.
argument-hint: "optional: what the project is, the tools, where issues go"
---

# Set up a repository

The result is an `AGENTS.md` that any agent, and any person, can work from. Everything in it is about this project. The user's own way of working (commit style, subagents, how to reply) is in their global rules and stays out, so that others who open the repository find nothing surprising.

`setup.sh` is in this skill's folder. Run it from inside the repository.

## 1. Look

`bash setup.sh look` prints what is there: remote, languages, rules files, issue tracker, docs, checks, and what the user wanted left alone. Read the README, the manifests and any existing rules files. In a folder that is no Git repository yet, offer `git init`.

Then it is one of two cases:

- **New**: no rules files, no workflow written down. Go to step 2.
- **Existing**: anything of that is there. Go to "An existing setup" first. Running this skill again is always this case.

### An existing setup

The setup that is there was chosen by somebody, so it stays until the user says otherwise. **Change nothing before they have answered**, not even by adding a file. If nobody can answer, give them the proposal and stop.

1. Run `bash setup.sh check` as well.
2. If nothing is missing or wrong, say that the setup is complete, and stop. No edit, no commit.
3. Otherwise show, in a few lines, what the project uses now, then a numbered list of proposals. For each: what would change in which file, why, and your suggestion. Typical ones: no issue tracker written down, a tool without its file, general rules in `CLAUDE.md` that other tools never see, a named file or command that is gone, two files that disagree.
4. Ask which to do: **all, some of the numbers, or none**. Add the questions of step 2 that are still open. Keep the project's own names, places and habits: adapt to its issue tracker, docs folder and commit style instead of bringing yours.
5. Do only what they chose. For each part they want left as it is, run `bash setup.sh skip <part>` (`issues`, `map`, `tools`, …) and don't propose it again, unless they ask. None, or no clear answer: stop without a change.

## 2. Ask, once

Ask only what looking and the user's request did not answer, in one message, each with your suggestion:

1. **What is it**, in a sentence or two: for whom, and what matters most?
2. **Which tools** will work on it? Suggest the one you run in, plus those whose files are there already.
3. **Where do issues go?** GitHub Issues if the remote is GitHub, GitLab Issues if it is GitLab, else files in `.scratch/issues/`. "No tracker" is a fine answer: then `bash setup.sh skip issues`, and leave the section out.

If there is no remote and they want GitHub or GitLab, offer to create the repository, private unless they say otherwise. Wait for a yes: it is visible to others.

## 3. Write AGENTS.md

Keep what an existing one says and is still true. Use only the parts that have content, and only facts you checked. Rules come from the user, the existing files or the code; suggest one of your own in your answer, don't write it in. 30 lines are usual for a new project.

```markdown
# <Project>

<What it is, for whom, and what matters most.>

## Commands
<Install, run, test, build. Only those that exist.>

## Where things are
<A few lines: folder, what it holds. Docs worth reading, and when.>

## Rules
<What an agent would get wrong without being told: conventions that differ from the usual, things never to touch, and why.>

## Issues
<Where they are and how to reach them: `gh issue list`, or `.scratch/issues/<number>-<title>.md` with a `Status:` line.>

## Release
<How it goes live, and who may do it.>
```

Leave out what every agent knows (write clean code, test your changes) and what a check already enforces. Don't create empty docs: a glossary, decision records (`docs/adr/`) or other context files come with their first entry.

## 4. Files for the tools

`bash setup.sh tools claude gemini …` adds them. General rules stay in `AGENTS.md`; the other files import it, and hold only what is for that tool alone.

| Tool | File |
| --- | --- |
| Claude Code | `CLAUDE.md`: `@AGENTS.md`, then lines for Claude Code only |
| Gemini CLI | `GEMINI.md`: `@./AGENTS.md`, then lines for Gemini only |
| Codex, Cursor, OpenCode, Grok | none, they read `AGENTS.md`. Cursor and Grok have `.cursor/rules/` and `.grok/rules/` for rules of their own: only when there is one |

It never changes a file that exists, and says why. If the user agreed to it: move the general part into `AGENTS.md`, word for word, keep the rest below the import line, and show what moved. For a plain copy of `AGENTS.md`, add `--replace-copies`.

## 5. Check and finish

`bash setup.sh check` finds named files and commands that don't exist, a missing import, and a module map that is out of date. Fix each `FIX` line; a `look` line may be right, such as a path in another repository. If something changed, commit only these files (`docs: set up rules for agents`), and tell the user in a few lines what was written and what you left out.

## Module map

Only for a large project: `check` suggests it from 100 code files on, and a session is told once. It is `docs/MODULE_MAP.md`, a table with a row for each area, not for each file: path, what it is for, and the rules that are written nowhere else. Say in `AGENTS.md` to search it with `grep`, not to read it whole, and to change the row in the same commit as the code.
