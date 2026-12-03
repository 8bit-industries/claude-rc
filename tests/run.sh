#!/usr/bin/env bash
# Runs claude-rc's tests with bats: every *.bats in tests/. Each runs
# claude-rc against a throwaway HOME, with the fake systemctl, loginctl and
# claude in tests/stubs, so nothing on the machine running them is touched.
#
#   tests/run.sh                          every test
#   tests/run.sh tests/install.bats       one file
#   tests/run.sh --filter trust tests     anything else bats accepts
#
# Needs bats on the PATH, with python3, systemd-escape and `script`
# (util-linux) for the tests that need a terminal. It installs nothing
# itself: tests/install-bats.sh does, at the release the Pipeline pins.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)

# shellcheck disable=SC2034  # the colours are copied whole, used or not
# Copied verbatim from 8bit-industries/skills, docs/agents/walkthrough/base.sh,
# down to error(): its colours and the helpers used here. Copy again, never edit.
# ── colours and messages ──────────────────────────────────────────────────
# Empty when the output is not a terminal, so logs stay plain.
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && (( $(tput colors 2>/dev/null || echo 0) >= 8 )); then
  BOLD=$(tput bold) DIM=$(tput dim) RESET=$(tput sgr0)
  BLUE=$(tput setaf 4) GREEN=$(tput setaf 2)
  # A warning in bold amber (bold yellow without 256 colours), an error in
  # bold red.
  if (( "$(tput colors)" >= 256 )); then AMBER="$BOLD$(tput setaf 214)"; else AMBER="$BOLD$(tput setaf 3)"; fi
  ERROR=$BOLD$(tput setaf 1)
else
  BOLD="" DIM="" RESET="" BLUE="" GREEN="" AMBER="" ERROR=""
fi

# error goes to stderr, so it is in colour only when stderr is a terminal too.
error() { local c=""; if [[ -t 2 ]]; then c=$ERROR; fi; printf '  %s❌ %s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }

# This script's own: note and warn on stderr, next to error, and like error in
# colour only when stderr is a terminal too.
note_err() { local c=""; if [[ -t 2 ]]; then c=$DIM; fi; printf '  %s%s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }
warn_err() { local c=""; if [[ -t 2 ]]; then c=$AMBER; fi; printf '  %s⚠️  %s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }

# ── bats ────────────────────────────────────────────────────────────────────
# Missing is an error that says how to get it. Another version than the
# Pipeline's only warns: the tests may still pass, the Pipeline decides.
if ! command -v bats > /dev/null; then
  error "bats not installed: install the pinned release with"
  note_err "tests/install-bats.sh ~/.local"
  note_err "then put ~/.local/bin on your PATH"
  exit 1
fi
pinned=$("$here/install-bats.sh" --version)
installed=$(bats --version)
installed=${installed#Bats }
if [ "$installed" != "$pinned" ]; then
  warn_err "bats ${installed} here, the Pipeline runs ${pinned}: tests/install-bats.sh installs it"
fi

# ── run ─────────────────────────────────────────────────────────────────────
# With an empty stdin, as on the runner: a command or stub that reads input
# no test sends then fails at once, instead of waiting on your terminal.
if [ "$#" -eq 0 ]; then set -- "$here"; fi
exec bats --print-output-on-failure "$@" < /dev/null
