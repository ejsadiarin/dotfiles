# Golden Red Rose Configuration

- flexible, heavenly fast, and exquisite. A beautiful crossover of practicality and aesthetics.

- mainly focused on having fast keymaps/keybindings with the least mental overhead possible

- if you like this, you will surely love [Wizardry: The Akashic Records of Technology](https://github.com/ejsadiarin/wizardry)
    - where all my knowledge, philosophy, scripts, magic spells, and configuration are archived.

> [!IMPORTANT]
> **The previous BSPWM configs has been moved into a separate branch `bspwm-dots`**
> ![bspwm-dots-pic](./bspwm-best-rice.png)
>
> _I now use Fedora KDE with my minimal terminal configs and KDE configs_

# Installation

- Install all including submodules (dotfiles, nvim, scripts-magic-spells)

```bash
git clone https://github.com/ejsadiarin/dotfiles.git --recurse-submodules
```

> [!IMPORTANT]
> All under `config/` should be in your `~/.config/` directory

## Fast Install via symlinks

- `fast-install` - git pulls (recursively) and symlinks necessary configs only

```bash
chmod +x fast-install
./fast-install
```

- `install-skills-opencode` - third-party skills for OpenCode (Codex, Cursor, ...) into `~/.agents/skills`; OpenCode MCP servers live in `config/opencode/opencode.jsonc`
- `install-skills-mcp-claude` - Claude Code skills (third-party + `skills/skills/`) into `~/.claude/skills`, the `mattpocock-skills` plugin, and MCP servers (see [`claude/README.md`](./claude/README.md))
- `link-agent-rules` - links the one global rules file, `agents/AGENTS.md`, to OpenCode, Codex and Gemini (Claude Code imports it in `claude/CLAUDE.md`), and `skills/skills/` into `~/.agents/skills`

The agent workflow, all tested by the `test` file beside each:

- `skills/skills/handoff/` - skill and scripts: watches context and usage limits, writes handoffs, continues after a reset
- `skills/skills/setup-repo/` - skill and script: sets up a repository for agents; `setup.sh check` finds outdated rules files
- `agents/hooks/git-guard.py` - refuses `git stash`, force pushes and throwing away uncommitted work

The install scripts are idempotent and called by `fast-install` and the Ansible `opencode`/`claude` roles (see [`skills/README.md`](./skills/README.md)).

```bash
./install-skills-opencode
./install-skills-mcp-claude
```

## Ansible-based Installation (Recommended for complete installation for all Linux Distros)

- via `ansible` - a more complete installation that includes installing packages, etc.

> [!IMPORTANT]
> You must have `ansible` installed on your machine first and the necessary collections (see below steps)

1. Install ansible using your package manager

```bash
# example for fedora/redhat (dnf)
sudo dnf install ansible
```

2. Install the necessary collections

```bash
ansible-galaxy collection install -r ./ansible/collection/requirements.yml
```

3. Pick installation (`full-config` or `terminal-config` only)

> [!NOTE]
> add `--check` flag in the `ansible-playbook ...` command for dry run to see what will be installed

- install `full-config.yml`

```bash
gpg -d ./ansible/master_password.gpg > ./ansible/master_password
ansible-playbook --vault-password-file ./ansible/master_password --ask-become-pass ./ansible/full-config.yml
rm -f ./ansible/master_password
```

- install `terminal-config.yml` (for servers/terminal configs install only)

```bash
gpg -d ./ansible/master_password.gpg > ./ansible/master_password
ansible-playbook --vault-password-file ./ansible/master_password --ask-become-pass ./ansible/terminal_config.yml
rm -f ./ansible/master_password
```

4. see [Post Installation section]() for other installation configs, etc.

- importing gpg keys, trust keys, and cleanups
- zsh, nvim, tmux plugin installations
- `.password-store` import
- nvim `Copilot auth`
- syncthing
- tailscale
- claude code (`claude` then `/login`; config symlinked from `claude/`)

### Details

- Neovim + Tmux + Kitty
- Zsh as main shell

### Ansible (Personal Guide)

- decrypt file > master_password ([see ansible README](./ansible/README.md))
- run `init_control_node`

#### !! WARNING: If you want to go this route, carefully see the steps below:

1. Before installing, check the `group_vars/all.yml`
    - go to `group_vars/all.yml` -> substitute your own `ssh`, `gpg` fields
        - create password file and encrypt for ssh and gpg as encrypted string ([see ansible README](./ansible/README.md))

## Install Whole BSPWM Rice Configuration (X11)

- Clone repository and install script

```bash
git clone https://github.com/ejsadiarin/dotfiles
```

- Navigate to dotfiles

```bash
cd ~/dotfiles/
```

- Make executable

```bash
chmod +x ExquisiteInstaller
```

- Execute script

```bash
./ExquisiteInstaller
```

**Git and SSH-agent**

- `Git`
    - `git config --global user.name "NAME_HERE"` & `git config --global user.email "EMAIL_HERE"`
    - check it with: `git config user.name` & `git config user.email`

- `SSH keys and SSH-agent`
    - Read docs starting here (up to testing ssh connection): https://docs.github.com/en/authentication/connecting-to-github-with-ssh/generating-a-new-ssh-key-and-adding-it-to-the-ssh-agent

## Post Installation (IMPORTANT!)

- **import and trust gpg keys**
- **zsh, neovim, and tmux plugins are 'separately installed' so we just need to open them to install the necessary plugins**

### zsh

- opening zsh will automatically install the plugins

```bash
zsh
```

### neovim

- opening nvim will also automatically install the plugins
    - do a `:checkhealth` after to see 'missing' deps, etc.

```bash
nvim
```

### tmux

- open tmux

```bash
tmux
```

- source the .tmux.conf file inside tmux

```bash
cd
tmux source .tmux.conf
```

- then install plugins with `<prefix>+I`
    - this config uses `M-Space` (or `Alt-Space`) as prefix
    - so do: `M-Space + I` (`Alt-Space + I`)
