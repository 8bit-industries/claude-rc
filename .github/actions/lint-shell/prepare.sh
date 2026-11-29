#!/usr/bin/env bash
# lint-shell: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the lint was called with.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}           # file the step's outputs are appended to
input_paths=${PATHS?}                      # input `paths`: one per line, empty means the checkout
input_severity=${SEVERITY?}                # input `severity`: error, warning, info or style
shellcheck_version=${SHELLCHECK_VERSION:?} # pinned shellcheck release
shellcheck_sha256=${SHELLCHECK_SHA256:?}   # sha256 of its release asset

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── severity ────────────────────────────────────────────────────────────────
# One of shellcheck's four levels; anything else stops here, before a
# download.
case "$input_severity" in
  error|warning|info|style) severity=$input_severity ;;
  "") severity=warning ;;
  *) echo "::error::severity must be error, warning, info or style, not '$input_severity'"; exit 2 ;;
esac

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed, NUL-separated into a file for lint.sh; the
# checkout when none is given. Counted for the heading.
paths="$runner_temp/$(basename "$action_path").paths"
: > "$paths"
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then printf '%s\0' "$line" >> "$paths"; fi
done <<< "$input_paths"
if [ ! -s "$paths" ]; then printf '.\0' > "$paths"; fi
count=$(tr -cd '\0' < "$paths" | wc -c)
if [ "$(tr -d '\0' < "$paths")" = . ] || [ "$(tr -d '\0' < "$paths")" = ./ ]; then
  linting="linting whole repository"
elif [ "$count" -eq 1 ]; then
  linting="linting 1 path"
else
  linting="linting ${count} paths"
fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs under it, and a blank line.
box "8bit industries" "SHELL LINTER" "shellcheck ${shellcheck_version} · ${linting} · from ${severity}"
inputs paths "$(tr '\0' '\n' < "$paths")" severity "$severity"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, the severity, and for the
# report the tool and when the lint started.
{
  echo "version=${shellcheck_version}"
  echo "sha256=${shellcheck_sha256}"
  echo "severity=${severity}"
  echo "tool=shellcheck ${shellcheck_version}"
  echo "started-at=$(date +%s)"
} >> "$github_output"
