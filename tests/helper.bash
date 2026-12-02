# shellcheck shell=bash
# Shared by every *.bats: a throwaway HOME, the fake systemctl, loginctl and
# claude in tests/stubs first on the PATH, and the checks the tests make. A
# test file loads it in its setup:
#
#   setup() { load helper; }
#
# Everything lands under $BATS_TEST_TMPDIR, which bats makes for each test
# and removes after it, so no test sees what another left behind and nothing
# on the machine running them is touched.

bats_require_minimum_version 1.5.0

# The repository, and the command under test (used by the test files).
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC2034
RC="$REPO_ROOT/src/claude-rc"

# A fresh HOME, fake systemd state (read and written by the stubs) and the
# stubs first on the PATH.
export HOME="$BATS_TEST_TMPDIR/home" STUB_STATE="$BATS_TEST_TMPDIR/systemd"
mkdir -p "$HOME" "$STUB_STATE/active" "$STUB_STATE/enabled"
: > "$STUB_STATE/log"
unset XDG_CONFIG_HOME XDG_STATE_HOME CLAUDE_RC_CONFIG STUB_LOGGED_OUT STUB_LINGER STUB_ACCEPT_TRUST
export PATH="$REPO_ROOT/tests/stubs:$PATH"

# None of git's repository variables. A git hook sets them (the pre-commit
# hooks keep GIT_INDEX_FILE), and the git the installer runs on a clone of
# its own would then read and write the index of the commit being made.
mapfile -t git_local < <(git rev-parse --local-env-vars | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)')
unset "${git_local[@]}" git_local

# ── running ─────────────────────────────────────────────────────────────────

# rc <arg>...: claude-rc with no terminal. bats' $output and $status hold
# what it printed (stdout and stderr) and its exit code.
rc() { run "$RC" "$@" < /dev/null; }

# rc_tty <input> <arg>...: claude-rc in a pseudo-terminal, typing the input.
rc_tty() {
  local input=$1 cmd
  shift
  printf -v cmd '%q ' "$RC" "$@"
  tty_run "$input" "$cmd"
}

# tty_run <input> <command>: a shell command in a pseudo-terminal, typing the
# input, with escape codes stripped from $output (tput's too: in a colour
# terminal, sgr0 starts with a character-set switch, ESC ( B). A pseudo-terminal doesn't
# pass on end-of-input, so a prompt the input doesn't answer would wait for
# ever: the run is cut off after 30 seconds instead. Its exit code is not
# kept: `script` reports its own.
tty_run() {
  local input=$1 cmd=$2
  # $output and $status are bats' own, read by the checks below.
  # shellcheck disable=SC2034
  output=$( { sleep 1; printf '%b' "$input"; sleep 1; } \
    | timeout 30 script -qec "stty cols 200 rows 40; $cmd" /dev/null 2>&1 \
    | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\x1b[()][0-9A-Za-z]//g' -e 's/\r//g')
  # shellcheck disable=SC2034
  status=0
}

# ── fixtures ────────────────────────────────────────────────────────────────

# config <json>: the user's config.
config() {
  mkdir -p "$HOME/.config/claude-rc"
  printf '%s\n' "$1" > "$HOME/.config/claude-rc/config.json"
}

# folder <path>... / repo <path>...: plain folders / git repositories.
folder() { local d; for d in "$@"; do mkdir -p "$d"; done; }
repo() { local d; for d in "$@"; do mkdir -p "$d/.git"; done; }

# trust <path>...: marks the folders trusted in ~/.claude.json, as accepting
# Claude Code's prompt does.
trust() {
  python3 - "$HOME/.claude.json" "$@" << 'PY'
import json, os, sys
config, paths = sys.argv[1], sys.argv[2:]
data = json.load(open(config)) if os.path.exists(config) else {}
for p in paths:
    data.setdefault("projects", {}).setdefault(p, {})["hasTrustDialogAccepted"] = True
json.dump(data, open(config, "w"))
PY
}

# trusted_flag <path>: the folder's hasTrustDialogAccepted, as Python prints it.
trusted_flag() {
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["projects"][sys.argv[2]]["hasTrustDialogAccepted"])' \
    "$HOME/.claude.json" "$1"
}

# unit <path> / dropin <path>: the folder's unit, and its drop-in.
unit() { printf 'claude-rc@%s.service' "$(systemd-escape --path "$1")"; }
dropin() { printf '%s/.config/systemd/user/%s.d/claude-rc.conf' "$HOME" "$(unit "$1")"; }

# ── checks ──────────────────────────────────────────────────────────────────
# Each fails the test with what it wanted; bats then prints the last output.

# fail <line>...: fails the test, printing the lines.
fail() { printf '%s\n' "$@" >&2; return 1; }

# $output and $status are bats' own, set by `run` or tty_run.
# shellcheck disable=SC2154
has() { [[ "$output" == *"$1"* ]] || fail "output lacks: $1"; }
# shellcheck disable=SC2154
lacks() { [[ "$output" != *"$1"* ]] || fail "output has: $1"; }
# shellcheck disable=SC2154
status_is() { [[ "$status" == "$1" ]] || fail "exit status $status, wanted $1"; }

installed_has() { [[ -f "$(dropin "$1")" ]] || fail "not installed (no drop-in): $1"; }
installed_lacks() { [[ ! -e "$(dropin "$1")" ]] || fail "installed (drop-in exists): $1"; }
is_active() { [[ -f "$STUB_STATE/active/$(unit "$1")" ]] || fail "not running: $1"; }
not_active() { [[ ! -f "$STUB_STATE/active/$(unit "$1")" ]] || fail "running: $1"; }
is_enabled() { [[ -f "$STUB_STATE/enabled/$(unit "$1")" ]] || fail "not enabled: $1"; }
not_enabled() { [[ ! -f "$STUB_STATE/enabled/$(unit "$1")" ]] || fail "enabled: $1"; }
