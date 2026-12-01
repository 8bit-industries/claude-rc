# 🤖🕹️ claude-rc

Start Claude Code sessions on your own machine from your phone or browser,
in any folder you choose.

The Claude mobile app and claude.ai/code can start a new session on your
machine only in a folder where `claude remote-control` is running. claude-rc
keeps one such server running per folder as a systemd user service, so every
folder you pick is available there. In a git repository each session gets its
own worktree; in any other folder sessions run in place.

> ℹ️ claude-rc is not affiliated with Anthropic.

---

## 🧭 Contents

- [Requirements](#-requirements)
- [Install](#-install)
- [Configuration](#️-configuration)
- [Usage](#-usage)
- [How it works](#-how-it-works)
- [Shell completion](#️-shell-completion)
- [Development](#-development)

---

### 🗂️ Repository layout

| Path | Contents |
|---|---|
| `src/claude-rc` | The command |
| `src/claude-rc@.service` | The systemd user unit |
| `src/config.default.json` | The settings used without a configuration of your own |
| `src/config.schema.json` | The configuration's JSON schema |
| `install.sh` | The installer: interactive, or `--unattended` |
| `tests/` | The tests, and the stand-ins they use for systemd and Claude Code |

---

## ✅ Requirements

- **Linux with systemd,** with user services.
- **The Claude Code command-line tool,**
  `claude`:
  [install it from code.claude.com](https://code.claude.com/docs/en/setup).
- **A Claude Pro, Max, Ultra, Team or Enterprise plan.**
  [Remote Control](https://code.claude.com/docs/en/remote-control) is not
  available with API keys, Amazon Bedrock, Google Vertex or a custom
  `ANTHROPIC_BASE_URL`. On Team and Enterprise plans an Owner enables it.
- **bash, git and python3.**

> ⚠️ The Claude desktop app alone is not enough: claude-rc runs the
> command-line tool.

> ℹ️ `claude-rc install` signs you in to Claude when you are not signed in.

---

## 🚀 Install

```bash
curl -fsSL https://raw.githubusercontent.com/8bit-industries/claude-rc/main/install.sh | bash
```

The installer guides you through four steps:

1. **Location:**
   it asks where to keep claude-rc (`~/.local/share/claude-rc`,
   `~/.claude-rc`, `~/Developer/claude-rc`, or a folder you type) and
   downloads it there.
2. **Command and service:**
   it links `claude-rc` into `~/.local/bin` and its service into
   `~/.config/systemd/user`.
3. **Configuration:**
   it creates `~/.config/claude-rc/config.json` from
   [src/config.default.json](src/config.default.json).
4. **Folders:**
   it offers to run `claude-rc install`, which lists the folders it found,
   sets up the ones you tick and offers to start them.

> ℹ️ An existing configuration is never replaced without your confirmation.

To install from a clone instead, run `./install.sh` in it.
`./install.sh --unattended` does the same without questions, for other
installers, and never changes an existing configuration. The links point into
the clone, so `git pull` there updates claude-rc.

---

## ⚙️ Configuration

claude-rc reads `~/.config/claude-rc/config.json`, in the same JSON format as
Claude Code's and VS Code's settings:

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
| `lookIn` | Folder names to look for. Every folder directly inside a folder with one of these names can get a server, wherever it is; hidden folders are skipped |
| `folders` | Folders to serve wherever they are, such as `~/dotfiles` |
| `depth` | How many levels below `/` and `~` to look for the `lookIn` folders (default 3) |

> ℹ️ Without a configuration of your own, claude-rc uses
> [src/config.default.json](src/config.default.json).

> ⚠️ claude-rc stops with an error when the file is not valid JSON. A value of
> the wrong type, or an unknown key, is reported and skipped.

The `$schema` line gives editors such as VS Code completion and validation
from [src/config.schema.json](src/config.schema.json). The search skips other
users' home folders, removable and network drives, and caches.
`claude-rc config` shows the settings in use.

---

## 🧰 Usage

Each command does one thing:

- **`install` / `uninstall`**
  set up or remove a folder's server, its systemd configuration.
- **`enable` / `disable`** switch whether a server starts on every startup.
- **`start` / `stop`** run or stop a server now.

Every command that changes servers takes folder names (or a path when two
folders share a name), `--all`, or a checklist of the folders it applies to.

> ⚠️ Without a terminal, such as in a script, these commands need folder names
> or `--all`.

| Command | What it does |
|---|---|
| `claude-rc status [folder...]` | Shows each folder: installed, running, started on startup, path |
| `claude-rc install [folder...]` | Sets up servers for folders that have none yet, then offers to start them |
| `claude-rc uninstall [folder...]` | Stops servers and removes their configuration |
| `claude-rc trust [folder...]` | Opens `claude` in each folder so you can accept its trust prompt |
| `claude-rc untrust [folder...]` | Revokes Claude's trust in folders and uninstalls their servers |
| `claude-rc start [folder...]` | Starts servers now |
| `claude-rc stop [folder...]` | Stops servers now |
| `claude-rc restart [folder...]` | Restarts servers, for example after `claude auth login` |
| `claude-rc enable [folder...]` | Starts servers on every startup |
| `claude-rc disable [folder...]` | Stops starting servers on startup |
| `claude-rc logs [folder...]` | Follows the servers' logs |
| `claude-rc config [init]` | Shows the settings in use, or creates your configuration |
| `claude-rc completions bash\|zsh` | Prints a shell completion script |

In the checklist, ↑ and ↓ move, space ticks, `a` ticks all or none, Enter
confirms and `q` cancels.

---

## 🔍 How it works

- **One service per folder:**
  `claude-rc@<path>.service`, named after the folder's full path. It runs
  `claude remote-control` in the folder through a login shell, so your usual
  `PATH` applies: with `--spawn worktree` in a git repository,
  `--spawn same-dir` anywhere else.
- **Session names:**
  the session each server starts with is named `<folder> agent`, or after its
  path when two folders share a name.
- **Trust:**
  a server running in the background cannot answer Claude's trust prompt, so
  `install` serves trusted folders only and offers to open `claude` in the
  others. claude-rc never sets the trust flag itself.
- **Startup:**
  servers start when you log in, or at boot with lingering on
  (`loginctl enable-linger`), which `install` offers.
- **State:**
  everything is systemd's own. A folder is installed when its service has
  claude-rc's drop-in,
  `~/.config/systemd/user/claude-rc@<path>.service.d/claude-rc.conf`, which
  also names its session.
- **Retries:** a server that fails 5 times in 10 minutes stops retrying.

---

## ⌨️ Shell completion

```bash
source <(claude-rc completions bash)
```

For zsh, write the output of `claude-rc completions zsh` to a `_claude-rc`
file on your `$fpath`. Tab completes commands and, for each command, only the
folders it applies to.

---

## 🧪 Development

The tests are written for [bats-core](https://github.com/bats-core/bats-core).
Install the release the pipeline uses, then run them:

```bash
tests/install-bats.sh ~/.local
```

```bash
tests/run.sh
```

Each test runs claude-rc against a temporary home folder, with stand-ins for
systemd and Claude Code, so nothing on your machine changes and no systemd
user session or Claude sign-in is needed. `tests/run.sh tests/install.bats`
runs one file, and `tests/run.sh --filter trust tests` runs only the tests
whose name contains `trust`.

> ℹ️ `tests/install-bats.sh` installs into `~/.local/bin`, which must be on
> your `PATH`. With another version of bats, `tests/run.sh` warns and runs
> the tests anyway.

Every pull request runs these tests, lints the workflows, shell scripts and
documentation, and scans for secrets, vulnerable dependencies and insecure
code. The linter's settings are in
[.github/configs/shell-linter.rc](.github/configs/shell-linter.rc), for
[ShellCheck](https://www.shellcheck.net).
