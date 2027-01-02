@~/dotfiles/agents/AGENTS.md

# Claude Code only

The rules above are shared with every other tool: put anything general there, not here.

- The cap on subagents is enforced in `~/.claude/settings.json` (`env`): `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS`, and `CLAUDE_CODE_WORKFLOW_MAX_CONCURRENT_AGENTS` for workflows.
- Give every subagent a `model` and an `effort`: Opus at medium where quality matters, Sonnet at medium or high for the rest. Not Opus at high: it eats the usage limit.
- Close to the 5-hour limit (the weekly one, on a plan without it), hooks refuse new subagents (85 %), stop running ones (90 %) and ask for a handoff (95 %). Another hook refuses `git stash`, force pushes and throwing away uncommitted work. Don't work around a refusal.
