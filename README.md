# 🕹️ claude-rc

Start Claude Code sessions on your own machine from your phone or browser,
in any folder you choose.

The Claude mobile app and claude.ai/code can start a new session on your
machine only in a folder where `claude remote-control` is running. claude-rc
keeps one such server running per folder as a systemd user service, so every
folder you install it in is available there. Sessions run in the folder
itself.

> ℹ️ claude-rc is not affiliated with Anthropic.

## 🧭 Contents

- [Requirements](#-requirements)
- [Getting started](#-getting-started)
  - [Update](#update)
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
| `install.sh` | The installer: interactive, or `--yes` |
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

## 🚀 Getting started

```bash
curl -fsSL https://raw.githubusercontent.com/8bit-industries/claude-rc/main/install.sh | bash
```

The installer shows one screen per stage and ends with a summary of what it
checked and linked, and where:

1. **Prerequisites:**
   it checks for systemd, python3, git and the Claude Code command-line tool.
2. **Location:**
   it asks where to keep claude-rc (`~/.local/share/claude-rc`,
   `~/.claude-rc`, `~/Developer/claude-rc`, or a folder you type).
3. **Download:** it clones claude-rc there.
4. **Link:**
   it links `claude-rc` into `~/.local/bin` and its service into
   `~/.config/systemd/user`.

Then serve a folder: `cd` into it and run `claude-rc install`.

To install from a clone instead, run `./install.sh` in it: it skips Location
and Download.

| Flag | What it does |
|---|---|
| `-y`, `--yes` | Takes every default without asking, and runs without a terminal |
| `-h`, `--help` | Shows the flags |

Piped from curl, the flags go after `bash -s --`.

```bash
curl -fsSL https://raw.githubusercontent.com/8bit-industries/claude-rc/main/install.sh | bash -s -- --yes
```

---

### Update

```bash
claude-rc update
```

`claude-rc update` pulls the clone the links point into and reloads systemd.
It then offers to restart the running servers, so they use the new version;
`claude-rc update --yes` restarts them without asking.

> ⚠️ Servers set up by a version that read `~/.config/claude-rc/config.json`
> may not be listed by `claude-rc status`, yet systemd keeps starting them.
> Before you update, run `claude-rc uninstall --all`. After the update, stop
> any left with `systemctl --user disable --now 'claude-rc@*'`, then run
> `claude-rc install` in each folder again.

> ℹ️ The old `~/.config/claude-rc/config.json` is no longer read. Delete it.

---

## 🧰 Usage

```bash
cd ~/projects
claude-rc install
```

`claude-rc install` sets up a server for the current folder and offers to
start it. `claude-rc install <path>...` sets up the folders you name.

Each command does one thing:

- **`install` / `uninstall`**
  set up or remove a folder's server, its systemd configuration.
- **`enable` / `disable`** switch whether a server starts on every startup.
- **`start` / `stop`** run or stop a server now.

Every command other than `install` and `trust` works on the installed
servers. It takes their folder names (or a path when two share a name),
`--all`, or a checklist of the installed servers.

> ⚠️ Without a terminal, such as in a script, these commands need folder names
> or `--all`.

> ℹ️ `claude-rc` without a command prints its usage and exits with an error.

| Command | What it does |
|---|---|
| `claude-rc install [path...]` | Sets up a server for each folder, the current one by default, then offers to start them |
| `claude-rc uninstall [folder...]` | Stops servers and removes their configuration |
| `claude-rc trust [path...]` | Opens `claude` in each folder, the current one by default, so you can accept its trust prompt |
| `claude-rc untrust [folder...]` | Revokes Claude's trust in folders, the current one by default, and uninstalls their servers |
| `claude-rc start [folder...]` | Starts servers now |
| `claude-rc stop [folder...]` | Stops servers now |
| `claude-rc restart [folder...]` | Restarts servers, for example after `claude auth login` |
| `claude-rc enable [folder...]` | Starts servers on every startup |
| `claude-rc disable [folder...]` | Stops starting servers on startup |
| `claude-rc status [folder...]` | Shows each installed server: running, started on startup, path |
| `claude-rc logs [folder...]` | Follows the servers' logs |
| `claude-rc update [--yes]` | Updates claude-rc, reloads systemd and restarts the running servers |
| `claude-rc completions bash\|zsh` | Prints a shell completion script |
| `claude-rc --help` | Lists every command |

In the checklist, ↑ and ↓ move, space ticks, `a` ticks all or none, Enter
confirms and `q` cancels.

## 🔍 How it works

- **One service per folder:**
  `claude-rc@<path>.service`, named after the folder's full path. It runs
  `claude remote-control --spawn same-dir` in the folder through a login
  shell, so your usual `PATH` applies. Every session runs in the folder
  itself, whether it is a git repository or not.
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
  everything is systemd's own, with no configuration file. A folder is
  installed when its service has claude-rc's drop-in,
  `~/.config/systemd/user/claude-rc@<path>.service.d/claude-rc.conf`, which
  also names its session.
- **Retries:** a server that fails 5 times in 10 minutes stops retrying.

## ⌨️ Shell completion

```bash
source <(claude-rc completions bash)
```

For zsh, write the output of `claude-rc completions zsh` to a `_claude-rc`
file on your `$fpath`. Tab completes commands, folders for `install` and
`trust`, and for every other command only the installed servers it applies
to.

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
