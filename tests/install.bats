#!/usr/bin/env bats
# install.sh: with --yes, piped from curl, and from a checkout.

setup() { load helper; }

# upstream: a clone of this repository on a main branch, for the installer to
# clone and later pull, as it clones GitHub's. Not $REPO_ROOT itself: a
# Pipeline checks a pull request out detached, and a clone of that has no
# branch to pull.
upstream() {
  local dir="$BATS_TEST_TMPDIR/upstream"
  [[ -d "$dir" ]] || { git clone -q "$REPO_ROOT" "$dir" && git -C "$dir" checkout -q -B main; }
  printf '%s' "$dir"
}

@test "installer with --yes links and creates no config" {
  run "$REPO_ROOT/install.sh" --yes < /dev/null
  status_is 0
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "claude-rc not linked: $output"
  [[ "$(readlink "$HOME/.config/systemd/user/claude-rc@.service")" == "$REPO_ROOT/src/claude-rc@.service" ]] || fail "unit not linked"
  [[ ! -e "$HOME/.config/claude-rc" ]] || fail "a config was created"
  # Every screen, with what --yes took, and no question waiting.
  has "CLAUDE-RC INSTALLER · stage 2/2"
  has "✔ done · 2 stages"
  grep -qE "^  claude-rc +→ ~/.local/bin/claude-rc$" <<< "$output" || fail "no summary line for claude-rc"
  run "$REPO_ROOT/install.sh" -y < /dev/null
  status_is 0
}

@test "installer with --yes from GitHub clones to the default without a terminal" {
  run bash -c "cat $(printf %q "$REPO_ROOT/install.sh") | CLAUDE_RC_REPO=$(printf %q "$(upstream)") bash -s -- --yes" < /dev/null
  status_is 0
  # shellcheck disable=SC2088  # the literal ~ the installer prints
  has "using ~/.8bit/claude-rc"
  [[ -f "$HOME/.8bit/claude-rc/src/claude-rc" ]] || fail "not cloned to the default"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$HOME/.8bit/claude-rc/src/claude-rc" ]] || fail "claude-rc not linked"
}

@test "installer -h prints the usage, and refuses an unknown flag" {
  run "$REPO_ROOT/install.sh" -h
  status_is 0
  has "Usage: install.sh [-y | --yes] [-h | --help]"
  run "$REPO_ROOT/install.sh" --frobnicate < /dev/null
  status_is 2
  has "❌ unknown flag --frobnicate"
}

@test "installer piped from curl asks where and installs" {
  local cmd; printf -v cmd 'cat %q | CLAUDE_RC_REPO=%q bash' "$REPO_ROOT/install.sh" "$(upstream)"
  # Contents, prerequisites, location: the second item (~/.local/share/claude-rc), download, link.
  tty_run '\r\r\e[B\r\r\r\r' "$cmd"
  has "CLAUDE-RC INSTALLER"
  has "CLAUDE-RC INSTALLER · stage 2/4"
  has "cloned claude-rc → ~/.local/share/claude-rc"
  has "✔ done · 4 stages"
  [[ -f "$HOME/.local/share/claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.local/share/claude-rc"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$HOME/.local/share/claude-rc/src/claude-rc" ]] || fail "claude-rc not linked"
  has "claude-rc install"
  [[ ! -e "$HOME/.config/claude-rc" ]] || fail "a config was created"
  # Again: the checkout is updated.
  tty_run '\r\r\e[B\r\r\r\r' "$cmd"
  has "updated ~/.local/share/claude-rc"
}

@test "installer clones and updates its own repository under a git hook's variables" {
  # A git hook hands down the repository being committed; neither the clone
  # nor the update of it may land in that repository or touch its index.
  local hooked="$BATS_TEST_TMPDIR/hooked" cmd
  git init -q "$hooked"
  printf -v cmd 'cat %q | GIT_DIR=%q GIT_INDEX_FILE=%q CLAUDE_RC_REPO=%q bash' \
    "$REPO_ROOT/install.sh" "$hooked/.git" "$hooked/.git/index" "$(upstream)"
  tty_run '\r\r\e[B\r\r\r\r' "$cmd"
  has "cloned claude-rc → ~/.local/share/claude-rc"
  [[ -f "$HOME/.local/share/claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.local/share/claude-rc"
  # Again: the checkout is updated.
  tty_run '\r\r\e[B\r\r\r\r' "$cmd"
  has "updated ~/.local/share/claude-rc"
  [[ ! -e "$hooked/.git/index" ]] || fail "the hook's index was written"
  [[ -z "$(git -C "$hooked" rev-parse --verify -q HEAD)" ]] || fail "the hook's repository got commits"
}

@test "installer from a checkout skips location and download" {
  local cmd; printf -v cmd 'bash %q' "$REPO_ROOT/install.sh"
  tty_run '\r\r\r' "$cmd"
  has "CLAUDE-RC INSTALLER · stage 2/2"
  has "Links"
  lacks "Location"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "not linked from this checkout"
}
