#!/usr/bin/env bash
# Installs bats-core, the framework the scripts' tests are written in, at its
# pinned release, under a destination of your choice.
#
#   tests/install-bats.sh <destination>   bats lands at <destination>/bin/bats
#   tests/install-bats.sh --version       prints the pinned version, for run.sh
#
#   tests/install-bats.sh ~/.local        on a machine and on the runner: no sudo
#
# bats-core publishes no release asset to checksum, so it is fetched at a
# pinned commit: a commit id is its own checksum. The pin is BATS_VERSION and
# BATS_COMMIT under `env:` on the 'Prepare' step of
# .github/actions/test-shell/action.yml, the action the Pipeline runs the
# tests with. Unless the environment sets them, they are read from that file.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: a pin to use instead of
# test-shell's, and the runner's own variables.
bats_version=${BATS_VERSION-}  # pinned bats-core release; read from test-shell when unset
bats_commit=${BATS_COMMIT-}    # the commit of that release; read from test-shell when unset
github_path=${GITHUB_PATH-}    # file whose lines later steps get on their PATH; unset on a machine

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

warn()  { printf '  %s⚠️  %s%s\n' "$AMBER" "$1" "$RESET"; }
# error goes to stderr, so it is in colour only when stderr is a terminal too.
error() { local c=""; if [[ -t 2 ]]; then c=$ERROR; fi; printf '  %s❌ %s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }

die() { error "$1"; exit 1; }

# ── pin ─────────────────────────────────────────────────────────────────────
# From the environment, otherwise the first `NAME: value` line of that name
# in test-shell's action.yml. Read with sed: a machine need not have yq.
pin_file="$(cd "$(dirname "$0")/.." && pwd)/.github/actions/test-shell/action.yml"
pinned() {
  [ -f "$pin_file" ] || return 0
  sed -nE "/^[[:space:]]*$1:/{s/^[[:space:]]*$1:[[:space:]]*[\"']?([^\"'[:space:]#]*).*/\1/p;q}" "$pin_file"
}
if [ -z "$bats_version" ]; then bats_version=$(pinned BATS_VERSION); fi
if [ -z "$bats_commit" ]; then bats_commit=$(pinned BATS_COMMIT); fi
[ -n "$bats_version" ] || die "no BATS_VERSION in the environment or in ${pin_file}"
[[ "$bats_commit" =~ ^[0-9a-f]{40}$ ]] \
  || die "BATS_COMMIT must be a 40-character commit id, in the environment or in ${pin_file}; got '${bats_commit}'"

# ── arguments ───────────────────────────────────────────────────────────────
case "${1-}" in
  --version) echo "$bats_version"; exit 0 ;;
  "" | -*) die "usage: $0 <destination> | --version" ;;
esac
mkdir -p "$1"
destination=$(cd "$1" && pwd)

# ── fetch ───────────────────────────────────────────────────────────────────
# bats-core at the pinned commit, checked to be that commit.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work"
git -C "$work" fetch -q --depth 1 https://github.com/bats-core/bats-core "$bats_commit"
git -C "$work" -c advice.detachedHead=false checkout -q FETCH_HEAD
test "$(git -C "$work" rev-parse HEAD)" = "$bats_commit"

# ── version ─────────────────────────────────────────────────────────────────
# What was fetched must call itself the pinned version: a commit bumped
# without its version, or the other way round, stops here, before anything
# at the destination is replaced.
fetched=$("$work/bin/bats" --version)
[ "$fetched" = "Bats ${bats_version}" ] \
  || die "commit ${bats_commit} is '${fetched}', not the pinned Bats ${bats_version}"

# ── install ─────────────────────────────────────────────────────────────────
# With bats-core's own installer, which takes the destination.
"$work/install.sh" "$destination"

# ── path ────────────────────────────────────────────────────────────────────
# tests/run.sh takes bats from the PATH. On the runner the later steps get
# the destination on theirs; on a machine that is yours to do.
case ":${PATH}:" in
  *":${destination}/bin:"*) ;;
  *)
    if [ -n "$github_path" ]; then
      echo "${destination}/bin" >> "$github_path"
    else
      warn "${destination}/bin not on your PATH: add it, then run tests/run.sh"
    fi
    ;;
esac
