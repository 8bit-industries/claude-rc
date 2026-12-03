#!/usr/bin/env bats
# install.sh: unattended, piped from curl, and from a checkout.

setup() { load helper; }

# config_file: where install.sh puts the user's config.
config_file() { printf '%s/.config/claude-rc/config.json' "$HOME"; }

@test "installer unattended links and creates the config" {
  run "$REPO_ROOT/install.sh" --unattended < /dev/null
  status_is 0
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "claude-rc not linked: $output"
  [[ "$(readlink "$HOME/.config/systemd/user/claude-rc@.service")" == "$REPO_ROOT/src/claude-rc@.service" ]] || fail "unit not linked"
  cmp -s "$(config_file)" "$REPO_ROOT/src/config.default.json" || fail "config not created from the default"
  lacks "Stage"
  printf '{"lookIn": ["mine"]}\n' > "$(config_file)"
  run "$REPO_ROOT/install.sh" --unattended < /dev/null
  status_is 0
  grep -q mine "$(config_file)" || fail "unattended run replaced the config"
}

@test "installer piped from curl asks where and installs" {
  local cmd; printf -v cmd 'cat %q | CLAUDE_RC_REPO=%q bash' "$REPO_ROOT/install.sh" "$REPO_ROOT"
  # Banner, prerequisites, location 2 (~/.claude-rc), download, link,
  # config (new, so no question), next: don't run install now.
  tty_run '\r\r2\r\r\r\r\rn\r' "$cmd"
  has "Stage 2/6 · Location"
  has "cloned claude-rc → ~/.claude-rc"
  has "Setup complete"
  [[ -f "$HOME/.claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.claude-rc"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$HOME/.claude-rc/src/claude-rc" ]] || fail "claude-rc not linked"
  [[ -f "$(config_file)" ]] || fail "config not created"
  # Again, with an edited config: the checkout is updated, and the config
  # is kept when replacing it is declined.
  printf '{"lookIn": ["mine"]}\n' > "$(config_file)"
  tty_run '\r\r2\r\r\r\rn\r\rn\r' "$cmd"
  has "updated ~/.claude-rc"
  has "already exists"
  grep -q mine "$(config_file)" || fail "the edited config was replaced"
}

@test "installer clones and updates its own repository under a git hook's variables" {
  # A git hook hands down the repository being committed; neither the clone
  # nor the update of it may land in that repository or touch its index.
  local hooked="$BATS_TEST_TMPDIR/hooked" cmd
  git init -q "$hooked"
  printf -v cmd 'cat %q | GIT_DIR=%q GIT_INDEX_FILE=%q CLAUDE_RC_REPO=%q bash' \
    "$REPO_ROOT/install.sh" "$hooked/.git" "$hooked/.git/index" "$REPO_ROOT"
  tty_run '\r\r2\r\r\r\r\rn\r' "$cmd"
  has "cloned claude-rc → ~/.claude-rc"
  [[ -f "$HOME/.claude-rc/src/claude-rc" ]] || fail "not cloned to ~/.claude-rc"
  # Again: the checkout is updated, and the config kept.
  tty_run '\r\r2\r\r\r\rn\r\rn\r' "$cmd"
  has "updated ~/.claude-rc"
  [[ ! -e "$hooked/.git/index" ]] || fail "the hook's index was written"
  [[ -z "$(git -C "$hooked" rev-parse --verify -q HEAD)" ]] || fail "the hook's repository got commits"
}

@test "installer from a checkout skips location and download" {
  local cmd; printf -v cmd 'bash %q' "$REPO_ROOT/install.sh"
  tty_run '\r\r\r\rn\r' "$cmd"
  has "Stage 2/4 · Link"
  lacks "Location"
  [[ "$(readlink "$HOME/.local/bin/claude-rc")" == "$REPO_ROOT/src/claude-rc" ]] || fail "not linked from this checkout"
}
