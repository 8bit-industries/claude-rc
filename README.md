# 🤖🕹️ claude-rc

Run a Claude Code Remote Control server per folder, managed with systemd.

Not affiliated with Anthropic.

The Claude mobile app and claude.ai/code can only start a new session on your
machine in a folder where `claude remote-control` is running. `claude-rc`
runs one server per folder as a systemd user service, so every folder you
pick shows up there. In a git repo each session gets its own worktree; any
other folder runs its sessions in place.

## 📑 Contents

- [✅ Requirements](#-requirements)
- [🚀 Install](#-install)
- [⚙️ Configuration](#️-configuration)
- [🧰 Commands](#-commands)
- [🔍 How it works](#-how-it-works)
- [⌨️ Shell completion](#️-shell-completion)
- [🧪 Development](#-development)

## ✅ Requirements

- Linux with systemd (user services).
- The **Claude Code CLI**, `claude`:
  [install it from code.claude.com](https://code.claude.com/docs/en/setup).
  The Claude desktop app alone isn't enough: claude-rc runs the CLI.
- A Claude **Pro, Max, Ultra, Team or Enterprise** plan.
  [Remote Control](https://code.claude.com/docs/en/remote-control) doesn't
  work with API keys, Amazon Bedrock, Google Vertex or a custom
  `ANTHROPIC_BASE_URL`. On Team and Enterprise an Owner turns it on first.
  `claude-rc install` logs you in if you aren't.
- bash, git and python3.

## 🚀 Install

```bash
curl -fsSL https://raw.githubusercontent.com/8bit-industries/claude-rc/main/install.sh | bash
```

A short wizard asks where to put the checkout (`~/.local/share/claude-rc`,
`~/.claude-rc`, `~/Developer/claude-rc`, or a folder you type), clones it,
links `claude-rc` into `~/.local/bin` and its unit into
`~/.config/systemd/user`, and creates `~/.config/claude-rc/config.json` from
[src/config.default.json](src/config.default.json). It never replaces a
config without asking. Then edit the config and run:

```bash
claude-rc install
```

It shows a checklist of the folders it found, sets them up and offers to
start them.

Or from a clone: `git clone https://github.com/8bit-industries/claude-rc.git`
and run `./install.sh` in it. `./install.sh --unattended` does the same with
no questions, for other installers, and never touches an existing config.
The links point into the checkout, so `git pull` there updates claude-rc.

## ⚙️ Configuration

`~/.config/claude-rc/config.json`, or
[src/config.default.json](src/config.default.json) when there is none. JSON,
like Claude Code's and VS Code's settings:

```json
{
  "$schema": "https://raw.githubusercontent.com/8bit-industries/claude-rc/main/src/config.schema.json",
  "lookIn": ["projects", "work"],
  "folders": ["~/dotfiles"],
  "depth": 3
}
```

| Key | Meaning |
|---|---|
| `lookIn` | Folder names to look for. Every folder directly inside a folder with one of these names can get a server, wherever it is; hidden ones are skipped |
| `folders` | Folders to serve wherever they are, such as `~/dotfiles` |
| `depth` | How many levels below `/` and `~` to look for the `lookIn` folders (default 3) |

The `$schema` line gives editors such as VS Code completion and validation
from [src/config.schema.json](src/config.schema.json). Strict JSON has no
comments. A wrong type or an unknown key is warned about and skipped; a file
that isn't JSON at all stops claude-rc with an error.

The search skips other users' homes, removable and network mounts, and
caches. `claude-rc config` shows the settings in use.

## 🧰 Commands

Each command does one thing:

- `install` / `uninstall` set up or remove a folder's server (its systemd
  config).
- `enable` / `disable` switch whether it starts on every startup.
- `start` / `stop` run or stop it now.

Every command that changes servers takes folder names (or a path when two
folders share a name), `--all`, or a checklist of the folders it would
change. Without a terminal, names or `--all` are required.

| Command | What it does |
|---|---|
| `claude-rc status [folder...]` | Each folder: installed, running, started on startup, path |
| `claude-rc install [folder...]` | Sets up servers for folders that have none yet, then offers to start them |
| `claude-rc uninstall [folder...]` | Stops servers and removes their config |
| `claude-rc trust [folder...]` | Opens `claude` in each folder so you can accept its trust prompt |
| `claude-rc untrust [folder...]` | Revokes Claude's trust in folders and uninstalls their server |
| `claude-rc start [folder...]` | Starts servers now |
| `claude-rc stop [folder...]` | Stops servers now |
| `claude-rc restart [folder...]` | Restarts servers, for example after `claude auth login` |
| `claude-rc enable [folder...]` | Starts servers on every startup |
| `claude-rc disable [folder...]` | Stops starting servers on startup |
| `claude-rc logs [folder...]` | Follows their logs |
| `claude-rc config [init]` | Shows the settings in use, or creates your config |
| `claude-rc completions bash\|zsh` | Prints a shell completion script |

The checklist: ↑/↓ to move, space to tick, `a` for all or none, Enter to
confirm, `q` to cancel.

## 🔍 How it works

- **One unit per folder**: `claude-rc@<path>.service`, named after the
  folder's full path. It runs `claude remote-control` there through a login
  shell, so your usual PATH is there: with `--spawn worktree` in a git repo,
  `--spawn same-dir` anywhere else.
- **Session names**: the session each server starts with is named
  `<folder> agent`, or after its path when two folders share a name.
- **Trust**: a background server can't answer Claude's trust prompt, so
  `install` only serves trusted folders and offers to open `claude` in the
  others. `trust` never sets the flag itself.
- **On startup**: servers start at login, or at boot with lingering on
  (`loginctl enable-linger`); `install` offers it.
- **State**: all of it is systemd's. A folder is installed when its unit has
  claude-rc's drop-in, `~/.config/systemd/user/claude-rc@<path>.service.d/claude-rc.conf`
  (which also names its session); running and on-startup are asked of
  systemd.
- **Giving up**: a server that fails 5 times in 10 minutes stops retrying.

## ⌨️ Shell completion

```bash
source <(claude-rc completions bash)
```

For zsh, write `claude-rc completions zsh` to a `_claude-rc` file on your
`$fpath`. Tab completes commands and, per command, only the folders it
applies to.

## 🧪 Development

```text
src/claude-rc            the command
src/claude-rc@.service   the systemd user unit
src/config.default.json  the settings used without a user config
src/config.schema.json   the config's JSON schema
install.sh               the installer: a wizard, or --unattended
tests/run.sh             the tests
tests/stubs/             fake systemctl, loginctl and claude for the tests
```

```bash
tests/run.sh
```

Each test runs `claude-rc` against a throwaway `HOME`, with the fakes in
`tests/stubs` first on `PATH`, so nothing on the machine is touched: no
systemd user session and no Claude login needed. `tests/run.sh install` runs
only the tests whose name contains `install`. CI runs them, shellcheck and a
gitleaks scan on every pull request.
