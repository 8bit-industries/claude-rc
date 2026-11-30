#!/usr/bin/env bats
# src/claude-rc: each command, against a throwaway HOME and the fake
# systemctl, loginctl and claude in tests/stubs.

setup() { load helper; }

# ── Config ──────────────────────────────────────────────────────────────────────

@test "config default is used without a user config" {
  rc config
  has "config.default"
  has "projects repos src"
  has "depth   3"
}

@test "config is parsed" {
  config '{"$schema": "x", "lookIn": ["crc-a", "crc-b"], "folders": ["~/elsewhere/tool"], "depth": 2}'
  rc config
  has "crc-a crc-b"
  # shellcheck disable=SC2088  # the literal ~ that `config` prints
  has "~/elsewhere/tool"
  has "depth   2"
}

@test "config warns about bad settings" {
  config '{"depth": "deep", "lookIn": "projects", "colour": "blue"}'
  rc config
  status_is 0
  has "depth must be a whole number"
  has "lookIn must be a list of names or paths"
  has "unknown setting colour"
  has "depth   3"
}

@test "config that isnt json is fatal" {
  config 'lookIn = projects'
  rc status
  status_is 1
  has "not valid JSON"
}

@test "config init copies the default once" {
  rc config init
  status_is 0
  cmp -s "$HOME/.config/claude-rc/config.json" "$(dirname "$RC")/config.default.json" || fail "not a copy of config.default.json"
  rc config init
  status_is 1
  has "already exists"
}

# ── Finding folders ─────────────────────────────────────────────────────────────

@test "finds every subfolder git or not" {
  config '{"lookIn": ["crc-work"]}'
  repo "$HOME/crc-work/app"
  folder "$HOME/crc-work/notes" "$HOME/crc-work/.hidden"
  rc status
  has "app"
  has "notes"
  lacks ".hidden"
}

@test "finds folders down to depth only" {
  config '{"lookIn": ["crc-work"], "depth": 2}'
  folder "$HOME/a/crc-work/near" "$HOME/a/b/c/crc-work/far"
  rc status
  has "near"
  lacks "far"
}

@test "listed folders are found anywhere" {
  config '{"lookIn": ["crc-none"], "folders": ["~/x/y/z/tool"]}'
  folder "$HOME/x/y/z/tool"
  rc status
  has "tool"
}

@test "names are matched literally" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/my-app"
  rc status my.app
  status_is 1
  has "no folder named my.app"
}

@test "a shared name needs a path" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/one/crc-work/app" "$HOME/two/crc-work/app"
  rc status app
  status_is 1
  has "more than one folder is named app"
  rc status "$HOME/one/crc-work/app"
  status_is 0
}

# ── install and uninstall ───────────────────────────────────────────────────────

@test "install by name only sets up the config" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/notes"
  trust "$HOME/crc-work/notes"
  rc install notes
  status_is 0
  has "installed notes"
  has "Start them with claude-rc enable and claude-rc start"
  installed_has "$HOME/crc-work/notes"
  not_active "$HOME/crc-work/notes"
  not_enabled "$HOME/crc-work/notes"
  grep -q 'CLAUDE_RC_NAME=notes agent' "$(dropin "$HOME/crc-work/notes")" || fail "session name not set"
}

@test "install in a terminal offers to start" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc_tty 'y\r' install app
  has "started app"
  is_active "$HOME/crc-work/app"
  is_enabled "$HOME/crc-work/app"
  rc_tty 'n\r' install web
  has "Start them later"
  installed_has "$HOME/crc-work/web"
  not_active "$HOME/crc-work/web"
  not_enabled "$HOME/crc-work/web"
}

@test "install skips an untrusted folder without a terminal" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  rc install app
  has "skipped"
  installed_lacks "$HOME/crc-work/app"
}

@test "install needs a login" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  export STUB_LOGGED_OUT=1
  rc install app
  status_is 1
  has "not logged in"
  installed_lacks "$HOME/crc-work/app"
}

@test "bulk commands need names or all without a terminal" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc install
  status_is 1
  has "pick folders in a terminal, name them, or pass --all"
  rc install --all
  installed_has "$HOME/crc-work/app"
  installed_has "$HOME/crc-work/web"
  for cmd in uninstall start stop restart enable disable logs; do
    rc "$cmd"
    [[ "$output" == *"pick folders in a terminal"* || "$output" == *"nothing to do"* ]] \
      || fail "$cmd without names: $output"
  done
}

@test "install checklist installs the ticked folders" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc_tty ' \rn\r' install      # untick the first (app), confirm, don't start
  installed_lacks "$HOME/crc-work/app"
  installed_has "$HOME/crc-work/web"
}

@test "install retires folders that are gone" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rmdir "$HOME/crc-work/app"
  rc install --all
  has "retired"
  installed_lacks "$HOME/crc-work/app"
}

@test "uninstall stops and removes the config" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rc enable app
  rc start app
  rc uninstall app
  has "uninstalled app"
  installed_lacks "$HOME/crc-work/app"
  not_active "$HOME/crc-work/app"
  not_enabled "$HOME/crc-work/app"
  [[ ! -e "$(dirname "$(dropin "$HOME/crc-work/app")")" ]] || fail "drop-in folder left behind"
}

# ── start, stop, enable, disable ────────────────────────────────────────────────

@test "start and stop only run or stop" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rc stop app
  has "nothing to do"
  rc start app
  has "started app"
  is_active "$HOME/crc-work/app"
  not_enabled "$HOME/crc-work/app"
  rc start app
  has "nothing to do"
  rc stop app
  has "stopped app"
  not_active "$HOME/crc-work/app"
  installed_has "$HOME/crc-work/app"
}

@test "enable and disable only switch startup" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rc enable app
  has "enabled app"
  is_enabled "$HOME/crc-work/app"
  not_active "$HOME/crc-work/app"
  rc enable app
  has "nothing to do"
  rc start app
  rc disable app
  has "disabled app"
  not_enabled "$HOME/crc-work/app"
  is_active "$HOME/crc-work/app"
  installed_has "$HOME/crc-work/app"
}

@test "commands refuse a folder that isnt installed" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/web"
  rc install web
  rc start app
  status_is 1
  has "app isn't installed"
}

# ── status ──────────────────────────────────────────────────────────────────────

@test "status shows each folder" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app"
  rc install app
  rc enable app
  rc start app
  rc status
  has "AT LOGIN"
  [[ "$(grep ' app ' <<< "$output")" == *"✓"*"✓"*"✓"* ]] || fail "app should be installed, running and enabled: $output"
  [[ "$(grep ' web ' <<< "$output")" == *"✗ untrusted"* ]] || fail "web should be untrusted: $output"
  export STUB_LINGER=yes
  rc status
  has "AT BOOT"
}

# ── trust and untrust ───────────────────────────────────────────────────────────

@test "trust opens claude and needs a terminal" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  rc trust app
  status_is 1
  has "trust needs a terminal"
  export STUB_ACCEPT_TRUST=1
  rc_tty '' trust app
  has "trusted app"
  [[ "$(trusted_flag "$HOME/crc-work/app")" == True ]] || fail "not trusted"
}

@test "untrust clears the flag and uninstalls" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rc untrust app
  has "uninstalled app"
  has "untrusted app"
  [[ "$(trusted_flag "$HOME/crc-work/app")" == False ]] || fail "still trusted"
  installed_lacks "$HOME/crc-work/app"
  rc untrust app
  has "wasn't trusted"
}

# ── Upgrades ────────────────────────────────────────────────────────────────────

@test "an old installed list becomes drop ins" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  local list
  for list in "$HOME/.config/claude-rc/installed" "$HOME/.local/state/claude-rc/installed"; do
    mkdir -p "$(dirname "$list")"
    printf '%s\n%s\n' "$HOME/crc-work/app" "$HOME/crc-work/gone" > "$list"
  done
  rc status
  installed_has "$HOME/crc-work/app"
  installed_lacks "$HOME/crc-work/gone"
  [[ ! -e "$HOME/.config/claude-rc/installed" && ! -e "$HOME/.local/state/claude-rc/installed" ]] \
    || fail "old list left behind"
}

@test "an old name drop in is renamed" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  local d; d=$(dirname "$(dropin "$HOME/crc-work/app")")
  mkdir -p "$d"
  printf '[Service]\nEnvironment="CLAUDE_RC_NAME=app agent"\n' > "$d/name.conf"
  rc status
  installed_has "$HOME/crc-work/app"
  [[ ! -e "$d/name.conf" ]] || fail "name.conf left behind"
}

@test "an old unit name is moved to the full path" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  local old; old="claude-rc@$(systemd-escape --path "crc-work/app" 2>/dev/null).service"
  mkdir -p "$HOME/.config/systemd/user/default.target.wants"
  : > "$HOME/.config/systemd/user/default.target.wants/$old"
  : > "$STUB_STATE/enabled/$old"
  rc status
  has "moved"
  installed_has "$HOME/crc-work/app"
  is_enabled "$HOME/crc-work/app"
  [[ ! -f "$STUB_STATE/enabled/$old" ]] || fail "old unit still enabled"
}

# ── Completion, help ────────────────────────────────────────────────────────────

@test "completion offers what each command applies to" {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc install app
  rc start app
  rc __complete install
  [[ "$output" == "web" ]] || fail "install should offer web only: $output"
  rc __complete stop
  [[ "$output" == "app" ]] || fail "stop should offer app only: $output"
  rc __complete start
  [[ -z "$output" ]] || fail "start should offer nothing: $output"
  rc __complete enable
  [[ "$output" == "app" ]] || fail "enable should offer app: $output"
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

@test "help and unknown commands" {
  rc help
  status_is 0
  has "claude-rc install [folder...]"
  rc frobnicate
  status_is 1
}
