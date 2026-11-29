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

# ── bats ────────────────────────────────────────────────────────────────────
# Missing is an error that says how to get it. Another version than the
# Pipeline's only warns: the tests may still pass, the Pipeline decides.
if ! command -v bats > /dev/null; then
  echo "bats is not installed. Install the pinned release with:" >&2
  echo "  tests/install-bats.sh ~/.local" >&2
  echo "and have ~/.local/bin on your PATH." >&2
  exit 1
fi
pinned=$("$here/install-bats.sh" --version)
installed=$(bats --version)
installed=${installed#Bats }
if [ "$installed" != "$pinned" ]; then
  echo "warning: this is bats ${installed}, the Pipeline runs ${pinned}; tests/install-bats.sh installs that one" >&2
fi

# ── run ─────────────────────────────────────────────────────────────────────
# With an empty stdin, as on the runner: a command or stub that reads input
# no test sends then fails at once, instead of waiting on your terminal.
if [ "$#" -eq 0 ]; then set -- "$here"; fi
exec bats --print-output-on-failure "$@" < /dev/null
