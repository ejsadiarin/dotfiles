# claude

Claude Code user config, symlinked into `~/.claude/`:

| File | Linked to |
| --- | --- |
| `settings.json` | `~/.claude/settings.json` |
| `keybindings.json` | `~/.claude/keybindings.json` |
| `statusline-command.sh` | `~/.claude/statusline-command.sh` |

Installed by the `claude` Ansible role (`ansible/roles/claude`, part of `full_config.yml`) or by `fast-install`. Both link the config, then run `../install-skills-mcp-claude` for skills, plugins and MCP servers.

Manual setup (Linux or macOS):

```bash
mkdir -p ~/.claude
ln -sf ~/dotfiles/claude/settings.json ~/.claude/settings.json
ln -sf ~/dotfiles/claude/keybindings.json ~/.claude/keybindings.json
ln -sf ~/dotfiles/claude/statusline-command.sh ~/.claude/statusline-command.sh
```

Notes:

- `keybindings.json` only lists overrides; Claude Code merges it with its built-in defaults. Don't paste the full default list back in, or it will stop picking up new defaults. Ctrl+C and Ctrl+D are reserved and can't be rebound.
- `statusline-command.sh` shows a short model and effort (`O5.6·med`), context, 5-hour and weekly usage, the prompt cache countdown (bolt; snowflake = expired), the account name (email without the domain), the current directory and git branch (`*` = uncommitted changes; tree icon = in a worktree, shown under the main repo's directory), plus a handoff warning (arrow) for the last 100k tokens before the handoff point (needs `jq`; icons need a Nerd Font in the terminal you're looking at, not on the server. The Linux console, and local sessions with no Nerd Font installed, get plain text automatically; `STATUSLINE_ICONS=0` or `1` overrides; the email is read from `~/.claude.json` at runtime). It also records the token count for the `handoff` skill: at 90 % of the context, hooks in `settings.json` ask Claude to write a handoff. Then `/clear` and say "continue". `HANDOFF_AT=<tokens>` changes the threshold.
- `model: "opus"` always follows the newest Opus. `effortLevel` accepts low/medium/high/xhigh.
- Some commands (`/model`, `/config`) write to `settings.json`. If `ls -l ~/.claude/settings.json` ever shows a regular file instead of a link, copy it back here and re-link.
- MCP servers are registered at user scope by `install-skills-mcp-claude` (`~/.claude.json`, not tracked): Playwright via `claude mcp add --scope user playwright -- npx -y @playwright/mcp@latest` (needs Node). Context7 is provided by the claude.ai account connector, so don't add a local copy.
- Plugins: `install-skills-mcp-claude` runs `claude plugin marketplace add` / `claude plugin install`, which record `extraKnownMarketplaces` and `enabledPlugins` in `settings.json`. Third-party marketplaces don't auto-update by default, so they're set to `autoUpdate: true` here.
