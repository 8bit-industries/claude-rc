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
# BATS_COMMIT under `env:` on the 'Install bats' step of
# .github/workflows/pipeline.claude-rc.yaml. The Pipeline passes them in; on a
# machine nothing does, and they are read from that file.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what the Pipeline's
# 'Install bats' step passes in through env:, and the runner's own variables.
bats_version=${BATS_VERSION-}  # pinned bats-core release; read from the Pipeline when unset
bats_commit=${BATS_COMMIT-}    # the commit of that release; read from the Pipeline when unset
github_path=${GITHUB_PATH-}    # file whose lines later steps get on their PATH; unset on a machine

die() { printf '%s\n' "$1" >&2; exit 1; }

# ── pin ─────────────────────────────────────────────────────────────────────
# From the environment, otherwise the first `NAME: value` line of that name
# in the Pipeline. Read with sed: a machine need not have yq.
pipeline="$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/pipeline.claude-rc.yaml"
pinned() {
  [ -f "$pipeline" ] || return 0
  sed -nE "/^[[:space:]]*$1:/{s/^[[:space:]]*$1:[[:space:]]*[\"']?([^\"'[:space:]#]*).*/\1/p;q}" "$pipeline"
}
if [ -z "$bats_version" ]; then bats_version=$(pinned BATS_VERSION); fi
if [ -z "$bats_commit" ]; then bats_commit=$(pinned BATS_COMMIT); fi
[ -n "$bats_version" ] || die "no BATS_VERSION in the environment or in ${pipeline}"
[[ "$bats_commit" =~ ^[0-9a-f]{40}$ ]] \
  || die "BATS_COMMIT must be a 40-character commit id, in the environment or in ${pipeline}; got '${bats_commit}'"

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
      echo "${destination}/bin is not on your PATH: add it, then run tests/run.sh"
    fi
    ;;
esac
