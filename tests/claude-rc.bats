#!/usr/bin/env bats
# src/claude-rc: each command, against a throwaway HOME and the fake
# systemctl, loginctl and claude in tests/stubs.

setup() { load helper; }

# ── Usage ───────────────────────────────────────────────────────────────────────

@test "no arguments prints the usage" {
  rc
  status_is 1
  has "Usage: claude-rc <command> [folder...]"
  has "Run claude-rc --help for more information."
}

@test "help and unknown commands" {
  rc --help
  status_is 0
  has "install [path...]"
  lacks "config init"
  rc help
  status_is 0
  rc frobnicate
  status_is 1
  has "❌ claude-rc: unknown command frobnicate"
  has "Usage: claude-rc"
  rc config
  status_is 1
  has "unknown command config"
}

# ── install and uninstall ───────────────────────────────────────────────────────

@test "install without a path installs the current folder" {
  folder "$HOME/any/where/notes"
  trust "$HOME/any/where/notes"
  cd "$HOME/any/where/notes"
  rc install
  status_is 0
  has "installed notes"
  has "Start them with claude-rc enable and claude-rc start"
  installed_has "$HOME/any/where/notes"
  not_active "$HOME/any/where/notes"
  not_enabled "$HOME/any/where/notes"
  grep -q 'CLAUDE_RC_NAME=notes agent' "$(dropin "$HOME/any/where/notes")" || fail "session name not set"
  rc install
  has "notes is already installed"
}

@test "install takes paths, relative or not" {
  folder "$HOME/a/app" "$HOME/b/web"
  trust "$HOME/a/app" "$HOME/b/web"
  cd "$HOME/a"
  rc install app "$HOME/b/web"
  status_is 0
  installed_has "$HOME/a/app"
  installed_has "$HOME/b/web"
  rc install "$HOME/nope"
  status_is 1
  has "no folder $HOME/nope"
}

@test "install in a terminal offers to start" {
  folder "$HOME/app" "$HOME/web"
  trust "$HOME/app" "$HOME/web"
  rc_tty 'y\r' install "$HOME/app"
  has "started app"
  is_active "$HOME/app"
  is_enabled "$HOME/app"
  rc_tty 'n\r' install "$HOME/web"
  has "Start them later"
  installed_has "$HOME/web"
  not_active "$HOME/web"
  not_enabled "$HOME/web"
}

@test "install skips an untrusted folder without a terminal" {
  folder "$HOME/app"
  rc install "$HOME/app"
  has "⚠️  Claude hasn't trusted"
  has "skipped"
  installed_lacks "$HOME/app"
}

@test "install needs a login" {
  folder "$HOME/app"
  trust "$HOME/app"
  export STUB_LOGGED_OUT=1
  rc install "$HOME/app"
  status_is 1
  has "not logged in"
  installed_lacks "$HOME/app"
}

@test "install asks no login for a folder already installed" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  export STUB_LOGGED_OUT=1
  rc install "$HOME/app"
  status_is 0
  has "app is already installed"
  lacks "not logged in"
}

@test "install in a terminal offers to trust an untrusted folder" {
  folder "$HOME/app"
  export STUB_ACCEPT_TRUST=1
  rc_tty 'y\rn\r' install "$HOME/app"
  has "installed app"
  installed_has "$HOME/app"
}

@test "install resolves a symlinked folder to its real path" {
  folder "$HOME/real/app"
  ln -s "$HOME/real" "$HOME/link"
  trust "$HOME/real/app"
  cd "$HOME/link/app"
  rc install
  status_is 0
  installed_has "$HOME/real/app"
  installed_lacks "$HOME/link/app"
}

@test "uninstall all removes a server whose folder is gone" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rmdir "$HOME/app"
  rc uninstall --all
  has "uninstalled app"
  installed_lacks "$HOME/app"
}

@test "uninstall stops and removes the config" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rc enable app
  rc start app
  rc uninstall app
  has "uninstalled app"
  installed_lacks "$HOME/app"
  not_active "$HOME/app"
  not_enabled "$HOME/app"
  [[ ! -e "$(dirname "$(dropin "$HOME/app")")" ]] || fail "drop-in folder left behind"
}

@test "bulk commands need names or all without a terminal" {
  folder "$HOME/app" "$HOME/web"
  trust "$HOME/app" "$HOME/web"
  for cmd in uninstall start stop restart enable disable logs; do
    rc "$cmd"
    status_is 1
    has "no servers installed"
  done
  rc install "$HOME/app" "$HOME/web"
  for cmd in uninstall start stop restart enable disable logs; do
    rc "$cmd"
    [[ "$output" == *"pick folders in a terminal"* || "$output" == *"nothing to do"* ]] \
      || fail "$cmd without names: $output"
  done
  rc start --all
  is_active "$HOME/app"
  is_active "$HOME/web"
}

@test "the checklist lists only installed servers" {
  folder "$HOME/app" "$HOME/web" "$HOME/other"
  trust "$HOME/app" "$HOME/web" "$HOME/other"
  rc install "$HOME/app" "$HOME/web"
  rc_tty ' \r' start      # untick the first (app), confirm
  not_active "$HOME/app"
  is_active "$HOME/web"
  lacks "other"
  # shellcheck disable=SC2088  # the ~ claude-rc prints, not a path
  has "~/web"              # each row's description, drawn
  lacks "command not found"
}

@test "the checklist cuts a description by its columns, under a C locale too" {
  local box="$HOME/📦 boxes and more boxes" cmd
  folder "$HOME/app" "$box"
  trust "$HOME/app" "$box"
  rc install "$HOME/app" "$box"
  # 40 columns, less the label column (22) and the row's 11, leave 7: the
  # emoji counts two, so its description is cut whole, after ~/📦 b.
  printf -v cmd '%q ' "$RC" start
  tty_run 'q' "stty cols 40; TERM=xterm LC_ALL=C $cmd"
  # shellcheck disable=SC2088  # the ~ claude-rc prints, not a path
  has "~/app"
  # shellcheck disable=SC2088
  has "~/📦 b…"
  lacks "command not found"
}

# ── start, stop, enable, disable ────────────────────────────────────────────────

@test "start and stop only run or stop" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rc stop app
  has "nothing to do"
  rc start app
  has "started app"
  is_active "$HOME/app"
  not_enabled "$HOME/app"
  rc start app
  has "nothing to do"
  rc stop "$HOME/app"
  has "stopped app"
  not_active "$HOME/app"
  installed_has "$HOME/app"
}

@test "enable and disable only switch startup" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rc enable app
  has "enabled app"
  is_enabled "$HOME/app"
  not_active "$HOME/app"
  rc enable app
  has "nothing to do"
  rc start app
  rc disable app
  has "disabled app"
  not_enabled "$HOME/app"
  is_active "$HOME/app"
  installed_has "$HOME/app"
}

@test "commands refuse a folder that isnt installed" {
  folder "$HOME/app" "$HOME/web"
  trust "$HOME/web"
  rc install "$HOME/web"
  rc start "$HOME/app"
  status_is 1
  has "isn't installed"
  rc start nope
  status_is 1
  has "❌ claude-rc: no installed folder named nope"
}

@test "a shared name needs a path" {
  folder "$HOME/one/app" "$HOME/two/app"
  trust "$HOME/one/app" "$HOME/two/app"
  rc install "$HOME/one/app"
  rc install "$HOME/two/app"
  grep -q "CLAUDE_RC_NAME=~/two/app agent" "$(dropin "$HOME/two/app")" || fail "shared name not labelled by path"
  grep -q "CLAUDE_RC_NAME=~/one/app agent" "$(dropin "$HOME/one/app")" || fail "first folder kept its plain name"
  rc start app
  status_is 1
  has "more than one installed folder is named app"
  rc start "$HOME/one/app"
  status_is 0
  is_active "$HOME/one/app"
}

# ── status ──────────────────────────────────────────────────────────────────────

@test "status lists only the installed servers" {
  rc status
  status_is 0
  has "no servers installed"
  folder "$HOME/app" "$HOME/web" "$HOME/gone"
  trust "$HOME/app" "$HOME/web" "$HOME/gone"
  rc install "$HOME/app" "$HOME/gone"
  rc enable app
  rc start app
  rmdir "$HOME/gone"
  rc status
  status_is 0
  has "AT LOGIN"
  lacks "INSTALLED"
  lacks "web"
  [[ "$(grep ' app ' <<< "$output")" == *"✓"*"✓"* ]] || fail "app should be running and enabled: $output"
  [[ "$(grep ' gone ' <<< "$output")" == *"✗ gone"* ]] || fail "gone should show gone: $output"
  export STUB_LINGER=yes
  rc status
  has "AT BOOT"
  rc status web
  status_is 1
}

# ── trust and untrust ───────────────────────────────────────────────────────────

@test "trust opens claude in the current folder and needs a terminal" {
  folder "$HOME/app"
  cd "$HOME/app"
  rc trust
  status_is 1
  has "trust needs a terminal"
  export STUB_ACCEPT_TRUST=1
  rc_tty '' trust
  has "trusted ~/app"
  [[ "$(trusted_flag "$HOME/app")" == True ]] || fail "not trusted"
}

@test "untrust clears the flag and uninstalls" {
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rc untrust app
  has "uninstalled app"
  has "untrusted ~/app"
  [[ "$(trusted_flag "$HOME/app")" == False ]] || fail "still trusted"
  installed_lacks "$HOME/app"
  cd "$HOME/app"
  rc untrust
  has "wasn't trusted"
}

# ── update ──────────────────────────────────────────────────────────────────────

# checkout: a remote and a checkout of it holding claude-rc, as the installer
# makes one, with $RC run through a link to it as ~/.local/bin/claude-rc is.
checkout() {
  local remote="$BATS_TEST_TMPDIR/remote.git" seed="$BATS_TEST_TMPDIR/seed"
  git init -q --bare -b main "$remote"
  git init -q -b main "$seed"
  mkdir -p "$seed/src"
  cp "$RC" "$seed/src/claude-rc"
  gitc -C "$seed" add -A
  gitc -C "$seed" commit -q -m first
  gitc -C "$seed" push -q "$remote" main
  git clone -q "$remote" "$HOME/claude-rc"
  mkdir -p "$HOME/.local/bin"
  ln -s "$HOME/claude-rc/src/claude-rc" "$HOME/.local/bin/claude-rc"
  RC="$HOME/.local/bin/claude-rc"
  SEED=$seed
}
# gitc: git with an identity and no hooks, for the fixture's commits.
gitc() { git -c user.name=test -c user.email=test@example.com -c core.hooksPath=/dev/null "$@"; }

@test "update pulls the checkout and reloads systemd" {
  checkout
  rc update
  status_is 0
  has "already up to date"
  grep -qx 'daemon-reload' "$STUB_STATE/log" || fail "systemd not reloaded"
  printf 'new\n' > "$SEED/NEWS"
  gitc -C "$SEED" add NEWS
  gitc -C "$SEED" commit -q -m second
  gitc -C "$SEED" push -q "$BATS_TEST_TMPDIR/remote.git" main
  rc update
  status_is 0
  has "updated ~/claude-rc"
  [[ -f "$HOME/claude-rc/NEWS" ]] || fail "not pulled"
}

@test "update restarts the running servers with --yes, and says how without" {
  checkout
  folder "$HOME/app"
  trust "$HOME/app"
  rc install "$HOME/app"
  rc start app
  rc update
  has "claude-rc restart --all"
  lacks "restarted app"
  rc update --yes
  has "❔ Restart the 1 running servers now? [Y/n] yes (--yes)"
  has "restarted app"
  grep -qxF "restart $(unit "$HOME/app")" "$STUB_STATE/log" || fail "not restarted"
}

@test "update refuses outside a git checkout" {
  # A copy outside any repository: the tests' own claude-rc is in one.
  mkdir -p "$HOME/plain/src"
  cp "$RC" "$HOME/plain/src/claude-rc"
  RC="$HOME/plain/src/claude-rc"
  rc update
  status_is 1
  has "is not a git checkout"
}

# ── Completion ──────────────────────────────────────────────────────────────────

@test "completion offers the installed servers each command applies to" {
  folder "$HOME/app" "$HOME/web"
  trust "$HOME/app" "$HOME/web"
  rc install "$HOME/app" "$HOME/web"
  rc start app
  rc __complete install
  [[ -z "$output" ]] || fail "install is completed by the shell, not __complete: $output"
  rc __complete stop
  [[ "$output" == "app" ]] || fail "stop should offer app only: $output"
  rc __complete start
  [[ "$output" == "web" ]] || fail "start should offer web only: $output"
  rc __complete enable
  [[ "$output" == $'app\nweb' ]] || fail "enable should offer both: $output"
  rc __complete disable
  [[ -z "$output" ]] || fail "disable should offer nothing: $output"
}

@test "completion scripts parse" {
  rc completions bash
  bash -n <<< "$output" || fail "bash completion doesn't parse"
  if command -v zsh >/dev/null; then
    rc completions zsh
    zsh -n <<< "$output" || fail "zsh completion doesn't parse"
  fi
}
