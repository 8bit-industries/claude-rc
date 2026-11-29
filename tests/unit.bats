#!/usr/bin/env bats
# src/claude-rc@.service: the unit's ExecStart, run as systemd would.

setup() { load helper; }

# exec_start DIR: run the unit's ExecStart in DIR, as systemd would (`$$` is
# a literal `$`), with the fake claude, and print what claude was called with.
exec_start() {
  local cmd
  cmd=$(sed -n "s/^ExecStart=\\/bin\\/bash -lc '\\(.*\\)'$/\\1/p" "$(dirname "$RC")/claude-rc@.service")
  cmd="${cmd//\$\$/\$}"
  ( cd "$1" && bash -c "$cmd" ) || return $?
  grep '^claude remote-control' "$STUB_STATE/log" | tail -1
}

@test "unit uses worktrees only in git repos" {
  repo "$HOME/app"
  folder "$HOME/notes"
  [[ "$(exec_start "$HOME/app")" == "claude remote-control --name app agent --spawn worktree" ]] \
    || fail "git repo: $(exec_start "$HOME/app")"
  [[ "$(exec_start "$HOME/notes")" == "claude remote-control --name notes agent --spawn same-dir" ]] \
    || fail "plain folder: $(exec_start "$HOME/notes")"
  CLAUDE_RC_NAME="custom agent" exec_start "$HOME/notes" | grep -q -- '--name custom agent' \
    || fail "CLAUDE_RC_NAME not used"
}

@test "unit refuses the root folder" {
  local rc=0
  exec_start / > /dev/null 2>&1 || rc=$?
  [[ "$rc" == 2 ]] || fail "exit $rc, wanted 2"
}
