# claude-rc

Runs a Claude Code Remote Control server per folder, managed with systemd, so a session can be started from a phone or the browser in any folder chosen. Published as open source on purpose, so public. Its own Project, `claude-rc`. infra (`8bit-industries/infra`) manages its settings, labels and rulesets with Terraform.

## Agent skills

### Issue tracker and triage labels

GitHub issues on `8bit-industries/claude-rc`. No board. The conventions are the same in every repository and live in `8bit-industries/skills`; read both before you create or change an issue, or pick one to work on:

```bash
gh api repos/8bit-industries/skills/contents/docs/agents/issue-tracker.md -H "Accept: application/vnd.github.raw"
gh api repos/8bit-industries/skills/contents/docs/agents/triage-labels.md -H "Accept: application/vnd.github.raw"
```

The `skills` repository is private. Without access, follow the labels and issue types already in use here and ask the maintainer.

### Domain docs

No CONTEXT.md yet: `/domain-modeling` writes it when a term needs pinning down.

### Git workflow

Work in a worktree under `.worktrees/`, never on `main`, on a branch named `<type>/[<issue>-]<slug>`. The rules are the same in every repository; read them before you create a branch or worktree:

```bash
gh api repos/8bit-industries/skills/contents/docs/agents/git-workflow.md -H "Accept: application/vnd.github.raw"
```

## Rules

- `.github/actions/`, `.github/configs/`, `.github/scripts/` and the `job.*` workflows are copies of the `actions` repository's job templates, because a public repository cannot call a private one's workflows. Update them by copying again (`copy-job-templates.sh` in `actions`), never by hand.
