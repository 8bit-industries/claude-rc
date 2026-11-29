#!/usr/bin/env bash
# scan-workflows: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the scan was called with.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
input_paths=${PATHS?}                # input `paths`: one per line, empty means the checkout
zizmor_version=${ZIZMOR_VERSION:?}   # pinned zizmor release
zizmor_sha256=${ZIZMOR_SHA256:?}     # sha256 of its release asset

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed, NUL-separated into a file for scan.sh; the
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
  scanning="scanning whole repository"
elif [ "$count" -eq 1 ]; then
  scanning="scanning 1 path"
else
  scanning="scanning ${count} paths"
fi

# ── files ───────────────────────────────────────────────────────────────────
# Fails before any download when the paths hold no workflow or action, the
# same files scan.sh picks: a workflow, an action.yml, or a YAML file named
# as a path itself. The scan was asked for, so finding nothing means its
# paths are wrong.
mapfile -d '' -t targets < "$paths"
found=0
while IFS= read -r -d '' file; do
  named=false
  for target in "${targets[@]}"; do
    if [ "$file" = "${target#./}" ]; then named=true; fi
  done
  case "$file" in
    .github/workflows/*.yml | .github/workflows/*.yaml | */.github/workflows/*.yml | */.github/workflows/*.yaml \
      | action.yml | action.yaml | */action.yml | */action.yaml) found=$((found + 1)) ;;
    *.yml | *.yaml) if [ "$named" = true ]; then found=$((found + 1)); fi ;;
  esac
done < <(git ls-files -z -- "${targets[@]}")
if [ "$found" -eq 0 ]; then
  echo "::error::no workflow or action under the paths: $(tr '\0' ' ' < "$paths")"
  exit 1
fi
if [ "$found" -eq 1 ]; then scanning="${scanning} · 1 file"; else scanning="${scanning} · ${found} files"; fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs under it, and a blank line.
box "8bit industries" "WORKFLOW SCANNER" "zizmor ${zizmor_version} · ${scanning}"
inputs paths "$(tr '\0' '\n' < "$paths")"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, and for the report the
# tool and when the scan started.
echo "version=${zizmor_version}" >> "$github_output"
echo "sha256=${zizmor_sha256}" >> "$github_output"
echo "tool=zizmor ${zizmor_version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
