# Local instructions

`claude-rc` runs a Claude Code Remote Control server per folder, managed with systemd, so a session can be started from a phone or the browser in any folder chosen. Published as open source on purpose, so public. Part of the `claude-rc` Project.

## Rules

- `.github/actions/`, `.github/configs/`, `.github/scripts/` and the `job.*` workflows are copies of shared job templates, because a public repository cannot call private workflows. Update them by copying again, never by hand.
