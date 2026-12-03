#!/usr/bin/env bats
# install.sh: unattended, piped from curl, and from a checkout.

setup() { load helper; }

@test "installer unattended links and creates no config" {
  run "$REPO_ROOT/install.sh" --unattended < /dev/null
  status_is 0
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "claude-rc not linked: $output"
  [[ "$(readlink "$HOME/.config/systemd/user/claude-rc@.service")" == "$REPO_ROOT/src/claude-rc@.service" ]] || fail "unit not linked"
  [[ ! -e "$HOME/.config/claude-rc" ]] || fail "a config was created"
  lacks "Stage"
  run "$REPO_ROOT/install.sh" --unattended < /dev/null
  status_is 0
}

@test "installer piped from curl asks where and installs" {
  local cmd; printf -v cmd 'cat %q | CLAUDE_RC_REPO=%q bash' "$REPO_ROOT/install.sh" "$REPO_ROOT"
  # Banner, prerequisites, location 2 (~/.claude-rc), download, link.
  tty_run '\r\r2\r\r\r\r' "$cmd"
  has "Stage 2/4 · Location"
  has "cloned claude-rc → ~/.claude-rc"
  has "Setup complete"
  [[ -f "$HOME/.claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.claude-rc"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$HOME/.claude-rc/src/claude-rc" ]] || fail "claude-rc not linked"
  has "claude-rc install"
  [[ ! -e "$HOME/.config/claude-rc" ]] || fail "a config was created"
  # Again: the checkout is updated.
  tty_run '\r\r2\r\r\r\r' "$cmd"
  has "updated ~/.claude-rc"
}

@test "installer clones and updates its own repository under a git hook's variables" {
  # A git hook hands down the repository being committed; neither the clone
  # nor the update of it may land in that repository or touch its index.
  local hooked="$BATS_TEST_TMPDIR/hooked" cmd
  git init -q "$hooked"
  printf -v cmd 'cat %q | GIT_DIR=%q GIT_INDEX_FILE=%q CLAUDE_RC_REPO=%q bash' \
    "$REPO_ROOT/install.sh" "$hooked/.git" "$hooked/.git/index" "$REPO_ROOT"
  tty_run '\r\r2\r\r\r\r' "$cmd"
  has "cloned claude-rc → ~/.claude-rc"
  [[ -f "$HOME/.claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.claude-rc"
  # Again: the checkout is updated.
  tty_run '\r\r2\r\r\r\r' "$cmd"
  has "updated ~/.claude-rc"
  [[ ! -e "$hooked/.git/index" ]] || fail "the hook's index was written"
  [[ -z "$(git -C "$hooked" rev-parse --verify -q HEAD)" ]] || fail "the hook's repository got commits"
}

@test "installer from a checkout skips location and download" {
  local cmd; printf -v cmd 'bash %q' "$REPO_ROOT/install.sh"
  tty_run '\r\r\r' "$cmd"
  has "Stage 2/2 · Link"
  lacks "Location"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "not linked from this checkout"
}
