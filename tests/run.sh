#!/usr/bin/env bash
#
# Tests for claude-rc. Each test runs claude-rc against a throwaway HOME,
# with the fake systemctl, loginctl and claude in tests/stubs, so nothing on
# the machine running them is touched. Needs bash, python3, systemd-escape
# and `script` (util-linux) for the tests that need a terminal.
#
#   tests/run.sh            every test
#   tests/run.sh install    the tests whose name contains "install"

set -uo pipefail

TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RC="$(dirname "$TESTS_DIR")/src/claude-rc"
FILTER="${1:-}"
PASSED=0 FAILED=0 FAILURES=()

# ── Harness ───────────────────────────────────────────────────────────────

# setup: a fresh HOME, fake systemd state and the stubs first on PATH.
setup() {
  T=$(mktemp -d)
  export HOME="$T/home" STUB_STATE="$T/systemd"
  mkdir -p "$HOME" "$STUB_STATE/active" "$STUB_STATE/enabled"
  : > "$STUB_STATE/log"
  unset XDG_CONFIG_HOME XDG_STATE_HOME CLAUDE_RC_CONFIG STUB_LOGGED_OUT STUB_LINGER STUB_ACCEPT_TRUST
  export PATH="$TESTS_DIR/stubs:$ORIGINAL_PATH"
}
teardown() { [[ -n "${T:-}" && -d "$T" ]] && rm -rf -- "$T"; }

# rc ARG...: run claude-rc with no terminal; output in $OUT, status in $STATUS.
rc() { STATUS=0; OUT=$("$RC" "$@" < /dev/null 2>&1) || STATUS=$?; }

# rc_tty INPUT ARG...: run claude-rc in a pseudo-terminal, typing INPUT. A
# pseudo-terminal doesn't pass on end-of-input, so a prompt INPUT doesn't
# answer would wait forever: the run is cut off after 30 seconds instead.
rc_tty() {
  local input="$1"; shift
  local cmd; printf -v cmd '%q ' "$RC" "$@"
  tty_run "$input" "$cmd"
}

# tty_run INPUT COMMAND: run a shell COMMAND in a pseudo-terminal, typing
# INPUT; output (escape codes stripped) in $OUT.
tty_run() {
  local input="$1" cmd="$2"
  OUT=$( { sleep 1; printf '%b' "$input"; sleep 1; } \
    | timeout 30 script -qec "stty cols 200 rows 40; $cmd" /dev/null 2>&1 \
    | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')
  STATUS=0
}

# config JSON: write the user's config.
config() { mkdir -p "$HOME/.config/claude-rc"; printf '%s\n' "$1" > "$HOME/.config/claude-rc/config.json"; }

# folder PATH... / repo PATH...: make plain folders / git repos.
folder() { local d; for d in "$@"; do mkdir -p "$d"; done; }
repo()   { local d; for d in "$@"; do mkdir -p "$d/.git"; done; }

# trust PATH...: mark folders trusted in ~/.claude.json.
trust() {
  python3 - "$HOME/.claude.json" "$@" <<'PY'
import json, os, sys
config, paths = sys.argv[1], sys.argv[2:]
data = json.load(open(config)) if os.path.exists(config) else {}
for p in paths:
    data.setdefault("projects", {}).setdefault(p, {})["hasTrustDialogAccepted"] = True
json.dump(data, open(config, "w"))
PY
}
trusted_flag() {
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["projects"][sys.argv[2]]["hasTrustDialogAccepted"])' \
    "$HOME/.claude.json" "$1"
}

unit()  { printf 'claude-rc@%s.service' "$(systemd-escape --path "$1")"; }
dropin() { printf '%s/.config/systemd/user/%s.d/claude-rc.conf' "$HOME" "$(unit "$1")"; }

fail() { printf '    %s\n' "$*"; return 1; }
has()      { [[ "$OUT" == *"$1"* ]] || fail "output lacks: $1" "--- output:" "$OUT"; }
lacks()    { [[ "$OUT" != *"$1"* ]] || fail "output has: $1" "--- output:" "$OUT"; }
status_is() { [[ "$STATUS" == "$1" ]] || fail "exit status $STATUS, wanted $1" "--- output:" "$OUT"; }
installed_has()   { [[ -f "$(dropin "$1")" ]] || fail "not installed (no drop-in): $1"; }
installed_lacks() { [[ ! -e "$(dropin "$1")" ]] || fail "installed (drop-in exists): $1"; }
is_active()   { [[ -f "$STUB_STATE/active/$(unit "$1")" ]] || fail "not running: $1"; }
not_active()  { [[ ! -f "$STUB_STATE/active/$(unit "$1")" ]] || fail "running: $1"; }
is_enabled()  { [[ -f "$STUB_STATE/enabled/$(unit "$1")" ]] || fail "not enabled: $1"; }
not_enabled() { [[ ! -f "$STUB_STATE/enabled/$(unit "$1")" ]] || fail "enabled: $1"; }

# run_test NAME: run test_NAME in a subshell with a fresh setup.
run_test() {
  local name="$1"
  [[ -z "$FILTER" || "$name" == *"$FILTER"* ]] || return 0
  # A plain command, not part of an `if`, `&&` or `||`: bash ignores `set -e`
  # in those, so a failed check wouldn't stop the test.
  local status
  ( setup; trap teardown EXIT; set -e; "test_$name" )
  status=$?
  if (( status == 0 )); then
    PASSED=$((PASSED + 1)); printf '  ✓ %s\n' "$name"
  else
    FAILED=$((FAILED + 1)); FAILURES+=("$name"); printf '  ✗ %s\n' "$name"
  fi
}

# ── Config ────────────────────────────────────────────────────────────────

test_config_default_is_used_without_a_user_config() {
  rc config
  has "config.default"
  has "projects repos src"
  has "depth   3"
}

test_config_is_parsed() {
  config '{"$schema": "x", "lookIn": ["crc-a", "crc-b"], "folders": ["~/elsewhere/tool"], "depth": 2}'
  rc config
  has "crc-a crc-b"
  # shellcheck disable=SC2088  # the literal ~ that `config` prints
  has "~/elsewhere/tool"
  has "depth   2"
}

test_config_warns_about_bad_settings() {
  config '{"depth": "deep", "lookIn": "projects", "colour": "blue"}'
  rc config
  status_is 0
  has "depth must be a whole number"
  has "lookIn must be a list of names or paths"
  has "unknown setting colour"
  has "depth   3"
}

test_config_that_isnt_json_is_fatal() {
  config 'lookIn = projects'
  rc status
  status_is 1
  has "not valid JSON"
}

test_config_init_copies_the_default_once() {
  rc config init
  status_is 0
  cmp -s "$HOME/.config/claude-rc/config.json" "$(dirname "$RC")/config.default.json" || fail "not a copy of config.default.json"
  rc config init
  status_is 1
  has "already exists"
}

# ── Finding folders ───────────────────────────────────────────────────────

test_finds_every_subfolder_git_or_not() {
  config '{"lookIn": ["crc-work"]}'
  repo "$HOME/crc-work/app"
  folder "$HOME/crc-work/notes" "$HOME/crc-work/.hidden"
  rc status
  has "app"
  has "notes"
  lacks ".hidden"
}

test_finds_folders_down_to_depth_only() {
  config '{"lookIn": ["crc-work"], "depth": 2}'
  folder "$HOME/a/crc-work/near" "$HOME/a/b/c/crc-work/far"
  rc status
  has "near"
  lacks "far"
}

test_listed_folders_are_found_anywhere() {
  config '{"lookIn": ["crc-none"], "folders": ["~/x/y/z/tool"]}'
  folder "$HOME/x/y/z/tool"
  rc status
  has "tool"
}

test_names_are_matched_literally() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/my-app"
  rc status my.app
  status_is 1
  has "no folder named my.app"
}

test_a_shared_name_needs_a_path() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/one/crc-work/app" "$HOME/two/crc-work/app"
  rc status app
  status_is 1
  has "more than one folder is named app"
  rc status "$HOME/one/crc-work/app"
  status_is 0
}

# ── install and uninstall ─────────────────────────────────────────────────

test_install_by_name_only_sets_up_the_config() {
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

test_install_in_a_terminal_offers_to_start() {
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

test_install_skips_an_untrusted_folder_without_a_terminal() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  rc install app
  has "skipped"
  installed_lacks "$HOME/crc-work/app"
}

test_install_needs_a_login() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  export STUB_LOGGED_OUT=1
  rc install app
  status_is 1
  has "not logged in"
  installed_lacks "$HOME/crc-work/app"
}

test_bulk_commands_need_names_or_all_without_a_terminal() {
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
    [[ "$OUT" == *"pick folders in a terminal"* || "$OUT" == *"nothing to do"* ]] \
      || fail "$cmd without names: $OUT"
  done
}

test_install_checklist_installs_the_ticked_folders() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc_tty ' \rn\r' install      # untick the first (app), confirm, don't start
  installed_lacks "$HOME/crc-work/app"
  installed_has "$HOME/crc-work/web"
}

test_install_retires_folders_that_are_gone() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  trust "$HOME/crc-work/app"
  rc install app
  rmdir "$HOME/crc-work/app"
  rc install --all
  has "retired"
  installed_lacks "$HOME/crc-work/app"
}

test_uninstall_stops_and_removes_the_config() {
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

# ── start, stop, enable, disable ──────────────────────────────────────────

test_start_and_stop_only_run_or_stop() {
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

test_enable_and_disable_only_switch_startup() {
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

test_commands_refuse_a_folder_that_isnt_installed() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/web"
  rc install web
  rc start app
  status_is 1
  has "app isn't installed"
}

# ── status ────────────────────────────────────────────────────────────────

test_status_shows_each_folder() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app"
  rc install app
  rc enable app
  rc start app
  rc status
  has "AT LOGIN"
  [[ "$(grep ' app ' <<< "$OUT")" == *"✓"*"✓"*"✓"* ]] || fail "app should be installed, running and enabled: $OUT"
  [[ "$(grep ' web ' <<< "$OUT")" == *"✗ untrusted"* ]] || fail "web should be untrusted: $OUT"
  export STUB_LINGER=yes
  rc status
  has "AT BOOT"
}

# ── trust and untrust ─────────────────────────────────────────────────────

test_trust_opens_claude_and_needs_a_terminal() {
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

test_untrust_clears_the_flag_and_uninstalls() {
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

# ── Upgrades ──────────────────────────────────────────────────────────────

test_an_old_installed_list_becomes_drop_ins() {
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

test_an_old_name_drop_in_is_renamed() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app"
  local d; d=$(dirname "$(dropin "$HOME/crc-work/app")")
  mkdir -p "$d"
  printf '[Service]\nEnvironment="CLAUDE_RC_NAME=app agent"\n' > "$d/name.conf"
  rc status
  installed_has "$HOME/crc-work/app"
  [[ ! -e "$d/name.conf" ]] || fail "name.conf left behind"
}

test_an_old_unit_name_is_moved_to_the_full_path() {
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

# ── The unit ──────────────────────────────────────────────────────────────

# exec_start DIR: run the unit's ExecStart in DIR, as systemd would (`$$` is
# a literal `$`), with the fake claude, and print what claude was called with.
exec_start() {
  local cmd
  cmd=$(sed -n "s/^ExecStart=\\/bin\\/bash -lc '\\(.*\\)'$/\\1/p" "$(dirname "$RC")/claude-rc@.service")
  cmd="${cmd//\$\$/\$}"
  ( cd "$1" && bash -c "$cmd" ) || return $?
  grep '^claude remote-control' "$STUB_STATE/log" | tail -1
}

test_unit_uses_worktrees_only_in_git_repos() {
  repo "$HOME/app"
  folder "$HOME/notes"
  [[ "$(exec_start "$HOME/app")" == "claude remote-control --name app agent --spawn worktree" ]] \
    || fail "git repo: $(exec_start "$HOME/app")"
  [[ "$(exec_start "$HOME/notes")" == "claude remote-control --name notes agent --spawn same-dir" ]] \
    || fail "plain folder: $(exec_start "$HOME/notes")"
  CLAUDE_RC_NAME="custom agent" exec_start "$HOME/notes" | grep -q -- '--name custom agent' \
    || fail "CLAUDE_RC_NAME not used"
}

test_unit_refuses_the_root_folder() {
  local rc=0
  exec_start / > /dev/null 2>&1 || rc=$?
  [[ "$rc" == 2 ]] || fail "exit $rc, wanted 2"
}

# ── install.sh ────────────────────────────────────────────────────────────

ROOT="$(dirname "$TESTS_DIR")"
CONFIG_FILE() { printf '%s/.config/claude-rc/config.json' "$HOME"; }

test_installer_unattended_links_and_creates_the_config() {
  STATUS=0; OUT=$("$ROOT/install.sh" --unattended < /dev/null 2>&1) || STATUS=$?
  status_is 0
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$ROOT/src/claude-rc" ]] || fail "claude-rc not linked: $OUT"
  [[ "$(readlink "$HOME/.config/systemd/user/claude-rc@.service")" == "$ROOT/src/claude-rc@.service" ]] || fail "unit not linked"
  cmp -s "$(CONFIG_FILE)" "$ROOT/src/config.default.json" || fail "config not created from the default"
  lacks "Stage"
  printf '{"lookIn": ["mine"]}\n' > "$(CONFIG_FILE)"
  STATUS=0; OUT=$("$ROOT/install.sh" --unattended < /dev/null 2>&1) || STATUS=$?
  status_is 0
  grep -q mine "$(CONFIG_FILE)" || fail "unattended run replaced the config"
}

test_installer_piped_from_curl_asks_where_and_installs() {
  local run; printf -v run 'cat %q | CLAUDE_RC_REPO=%q bash' "$ROOT/install.sh" "$ROOT"
  # Banner, prerequisites, location 2 (~/.claude-rc), download, link,
  # config (new, so no question), next: don't run install now.
  tty_run '\r\r2\r\r\r\r\rn\r' "$run"
  has "Stage 2/6 · Location"
  has "cloned claude-rc → ~/.claude-rc"
  has "Setup complete"
  [[ -f "$HOME/.claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.claude-rc"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$HOME/.claude-rc/src/claude-rc" ]] || fail "claude-rc not linked"
  [[ -f "$(CONFIG_FILE)" ]] || fail "config not created"
  # Again, with an edited config: the checkout is updated, and the config
  # is kept when replacing it is declined.
  printf '{"lookIn": ["mine"]}\n' > "$(CONFIG_FILE)"
  tty_run '\r\r2\r\r\r\rn\r\rn\r' "$run"
  has "updated ~/.claude-rc"
  has "already exists"
  grep -q mine "$(CONFIG_FILE)" || fail "the edited config was replaced"
}

test_installer_from_a_checkout_skips_location_and_download() {
  local run; printf -v run 'bash %q' "$ROOT/install.sh"
  tty_run '\r\r\r\rn\r' "$run"
  has "Stage 2/4 · Link"
  lacks "Location"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$ROOT/src/claude-rc" ]] || fail "not linked from this checkout"
}

# ── Completion, help ──────────────────────────────────────────────────────

test_completion_offers_what_each_command_applies_to() {
  config '{"lookIn": ["crc-work"]}'
  folder "$HOME/crc-work/app" "$HOME/crc-work/web"
  trust "$HOME/crc-work/app" "$HOME/crc-work/web"
  rc install app
  rc start app
  rc __complete install
  [[ "$OUT" == "web" ]] || fail "install should offer web only: $OUT"
  rc __complete stop
  [[ "$OUT" == "app" ]] || fail "stop should offer app only: $OUT"
  rc __complete start
  [[ -z "$OUT" ]] || fail "start should offer nothing: $OUT"
  rc __complete enable
  [[ "$OUT" == "app" ]] || fail "enable should offer app: $OUT"
  rc __complete disable
  [[ -z "$OUT" ]] || fail "disable should offer nothing: $OUT"
}

test_completion_scripts_parse() {
  rc completions bash
  bash -n <<< "$OUT" || fail "bash completion doesn't parse"
  if command -v zsh >/dev/null; then
    rc completions zsh
    zsh -n <<< "$OUT" || fail "zsh completion doesn't parse"
  fi
}

test_help_and_unknown_commands() {
  rc help
  status_is 0
  has "claude-rc install [folder...]"
  rc frobnicate
  status_is 1
}

# ── Run ───────────────────────────────────────────────────────────────────

ORIGINAL_PATH="$PATH"
echo "claude-rc tests"
while IFS= read -r name; do run_test "${name#test_}"; done \
  < <(declare -F | awk '{print $3}' | grep '^test_')
printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 )) || { printf 'failed: %s\n' "${FAILURES[@]}"; exit 1; }
