# 🤖🕹️ claude-rc

Run a Claude Code Remote Control server per repository, managed with systemd.

Not affiliated with Anthropic.

The Claude mobile app and claude.ai/code can only start a new session on your
machine in a folder where `claude remote-control` is running. `claude-rc`
runs one server per folder as a systemd user service, so every folder you
pick shows up there. In a git repository each session gets its own worktree;
any other folder runs its sessions in place.

## Requirements

- Linux with systemd (user services)
- [Claude Code](https://docs.claude.com/en/docs/claude-code) logged in with a
  claude.ai account: `claude auth login`
- bash, git and python3

## Install

```bash
git clone https://github.com/8bit-industries/claude-rc.git ~/.local/share/claude-rc
```

```bash
~/.local/share/claude-rc/install.sh
```

It links `claude-rc` into `~/.local/bin` and the `claude-rc@.service` unit
into `~/.config/systemd/user`. Both are links, so `git pull` in the checkout
updates them.

```bash
claude-rc config init
```

```bash
claude-rc install
```

`config init` copies [config.default](config.default) to
`~/.config/claude-rc/config`. Edit it to point at your repositories, then
`install` shows a checklist of the ones it found.

## Configuration

`~/.config/claude-rc/config`, or [config.default](config.default) when there
is none. Lines are `key = value`; `#` starts a comment.

| Key | Meaning |
|---|---|
| `folder` | A folder name to look for. Every folder directly inside a folder with that name can get a server, wherever it is; hidden ones are skipped. Repeatable |
| `repo` | A folder to serve wherever it is, such as `~/dotfiles`. Repeatable |
| `depth` | How many levels below `/` and `~` to look for those folders (default 3) |

```ini
folder = projects
folder = work
repo = ~/dotfiles
depth = 3
```

The search skips other users' homes, removable and network mounts, and
caches. `claude-rc config` shows the settings in use.

## Commands

Every command that changes servers takes repo names (folder names, or a path
when two repos share a name), `--all`, or a checklist of the repos it would
change. Without a terminal, names or `--all` are required.

| Command | What it does |
|---|---|
| `claude-rc status [repo...]` | Each repo: installed, running, started on startup, path |
| `claude-rc install [repo...]` | Installs servers for repos that have none yet |
| `claude-rc uninstall [repo...]` | Stops servers and forgets them |
| `claude-rc trust [repo...]` | Opens `claude` in each repo so you can accept its trust prompt |
| `claude-rc untrust [repo...]` | Revokes Claude's trust in repos and uninstalls their server |
| `claude-rc start [repo...]` | Starts installed servers that aren't running |
| `claude-rc stop [repo...]` | Stops running servers |
| `claude-rc restart [repo...]` | Restarts servers, for example after `claude auth login` |
| `claude-rc enable [repo...]` | Starts them on startup, and starts them now |
| `claude-rc disable [repo...]` | Stops starting them on startup, and stops them now |
| `claude-rc logs [repo...]` | Follows their logs |
| `claude-rc config [init]` | Shows the settings in use, or creates your config |
| `claude-rc completions bash\|zsh` | Prints a shell completion script |

The checklist: ↑/↓ to move, space to tick, `a` for all or none, Enter to
confirm, `q` to cancel.

## How it works

- **One unit per folder**: `claude-rc@<path>.service`, named after the
  folder's full path. It runs `claude remote-control` there through a login
  shell, so your usual PATH is there: with `--spawn worktree` in a git
  repository, `--spawn same-dir` anywhere else.
- **Session names**: the session each server starts with is named
  `<repo> agent`, or after its path when two repos share a folder name.
- **Trust**: a background server can't answer Claude's trust prompt, so
  `install` only serves trusted repos and offers to open `claude` in the
  others. `trust` never sets the flag itself.
- **On startup**: servers start at login, or at boot with lingering on
  (`loginctl enable-linger`); `install` offers it.
- **State**: running and on-startup come from systemd. Which repos are
  installed is kept in `~/.local/state/claude-rc/installed`, because systemd
  forgets a server that's installed but disabled.
- **Giving up**: a server that fails 5 times in 10 minutes stops retrying.

## Development

```text
src/claude-rc            the command
src/claude-rc@.service   the systemd user unit
src/config.default       the settings used without a user config
install.sh               links the command and the unit from a checkout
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

## Shell completion

```bash
source <(claude-rc completions bash)
```

For zsh, write `claude-rc completions zsh` to a `_claude-rc` file on your
`$fpath`. Tab completes commands and, per command, only the repos it applies
to.
