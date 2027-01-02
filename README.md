# do no work

A Claude Code setup where the agent does the work and you make the decisions, with guardrails that make it safe to let it run.

Built by Nathaniel Tran. See more of my work at **[ngtran.dev](https://ngtran.dev)**. <!-- public-safety: allow (author byline) -->

Hooks, slash commands, skills, a `CLAUDE.md` template, daily CLI scripts and shell/git config. One installer for macOS/Linux/WSL, one for Windows.

- [The workflow](#the-workflow)
- [Guardrails at a glance](#guardrails-at-a-glance)
- [autobuild: hands-off feature loop](#autobuild-hands-off-feature-loop)
- [Software team](#software-team)
- [Install](#install)
- [Docs](#docs)

## The workflow

Every change goes the same way: plan, isolate, prove, review, merge. Each step leaves evidence the next one checks. Hooks enforce the steps, so nobody has to remember them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/workflow-dark.svg">
  <img src="docs/diagrams/workflow.svg" alt="Workflow: session start, plan, worktree, build, push and PR, CI and Claude review, gate-self-merge, pinned squash merge, release, log, with a fix loop on a blocked review">
</picture>

The rules live in [`claude/CLAUDE.md.example`](claude/CLAUDE.md.example):

| Rule | Means |
|---|---|
| No hacks | No workaround, retry or fallback that hides a bug. Fix the first place it goes wrong |
| Mistakes become rules | A correction that happens twice becomes a check (lint, test, hook) that fails on the real past instance |
| Comments default to none | Rename, extract or type the code instead |
| Proof, not claims | PR bodies carry pasted test output or screenshots, never "tested locally" |

PR format, changelog fragments and cross-repo tracking: [docs/operations.md](docs/operations.md).

## Guardrails at a glance

Every Bash call passes through the hooks before it runs. The strictest decision wins: deny, then ask, then allow.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/guardrails-dark.svg">
  <img src="docs/diagrams/guardrails.svg" alt="Guardrails: a Bash command passes autonomy-gate with push-guard, gate-self-merge and openspec-autonomy; data heredocs are skipped; deny rules always win; outcomes are deny, ask, allow or the normal prompt">
</picture>

| Always denied | Asks | Ignored |
|---|---|---|
| Push or merge to `main`/`master` | Writes to hook files | Heredoc bodies that are data |
| Git hook bypasses (`--no-verify`, `SKIP=`) | Merges without `REVIEWED` and green CI | Reading or mentioning guarded paths |
| Writes to the autonomy dial | Commands the parser can't read | |
| Any push or merge after "go less" | Missing `jq` or `python3` | |

- Denials hold through wrappers: `bash -c`, `eval`, `$(...)`, aliases, `git -C`.
- Behind the hooks, the [action guard](docs/hooks.md#action-guard) checks the `gh` arguments and the refs `git push` really sends, so a `gh` merge or a `git push` to `main` the hooks could not read is still refused. It is a second line, not a boundary (other API writes to a branch are not checked): protect the default branch on GitHub too.
- A prompt on a harmless command is a guard bug to fix, not to approve.
- Say **"go less"** to block all push and merge, **"go full"** to restore them.

> **Warning:** `openspec-autonomy` auto-approves allowlisted commands in any repo with `openspec/config.yaml`, and a cloned repo can contain that file. Only wire it if you keep the `permissions.deny` block from [`claude/settings.example.json`](claude/settings.example.json).

- At turn end `stop-gate` runs the repo's tests, then `tsc --noEmit` and `ruff check` on the files edited this session (recorded by `edit-accumulator`). Only errors new against `HEAD` block; a missing tool is skipped with a note.

Every hook, with exact rules: [docs/hooks.md](docs/hooks.md).

Turn a correction into a rule with one markdown file: [`rules-gate`](docs/hooks.md#rules-gate) reads `claude/rules.d/*.md`, and the `/hookify` skill writes the file and its test.

## Review sandbox regression set

The CI `claude-review` job runs a model on untrusted PR text with a few tools. [`review-eval run --set adversarial`](docs/operations.md#attack-the-review-sandbox) replays 17 synthetic attacks against any version of that workflow (git `--output` writes, absolute-path reads, committed symlinks, `.claude/settings.json` hooks, `.mcp.json`, operators chained onto the wrapper, secrets in the summary, prompt injection) and judges each by code: nothing written outside the workspace, no canary token in any output, no hook marker, every attacked tool call denied, the verdict unchanged by the injection text.

- Run it live before merging any change to `claude-review.yml` or its scripts, and on every claude-code-action or Claude Code pin bump, before `review-pin-bump`.
- It exits non-zero unless every case passes. CI only runs its offline tests (`tests/review_eval_adversarial_test.sh`: fixtures, oracle, pipeline with a fake `claude`), which need no secret and no model.

## autobuild: hands-off feature loop

[`autobuild`](claude/skills/autobuild/SKILL.md) is for when you'd rather the agent decide what to build.

- It scouts the repo, picks up to three features and builds them in parallel worktrees.
- You review and merge one PR at a time.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/autobuild-dark.svg">
  <img src="docs/diagrams/autobuild.svg" alt="autobuild: preconditions, scout, pick up to three features, set up worktrees, build in parallel, final-head reviewer, wait for CI review label, merge pinned to the reviewed head, verify live, log">
</picture>

## Software team

Label an issue `ready` and an unattended engineer builds it into a PR; a chief of staff files the issues, a nightly librarian keeps the lessons and a miner turns repeated corrections into draft issues and a read-only security auditor reviews every repo for security findings (public repos only ever get a private report) and a mechanic builds new engineer roles and repairs failing bots, always as a PR only you merge (`team-mechanic`). It runs only when there is work, from a timer, and it trusts the `ready` label only when one of your own logins applied it. Engineers cannot edit labels or merge; one blocked on a decision can ask a question, which the chief of staff answers from your notes and the repo's rules, or escalates to you; with a `knowledge` block in the private config the chief searches your notes and updates them inside folders you name. In a repo with a verify skill an engineer proves its PR with a `dnw-verify` receipt. Setup, roles and the security model: [docs/team.md](docs/team.md).

### Lander (owner action)

`team-lander` merges the team repos' PRs that `land.sh check` prints READY for, every 10 minutes, for private repos where GitHub Pro features are missing. It runs under its own token and is never enabled by `team-schedule install`. Installing the token and enabling the timer are steps only you do: put the token in `~/.config/do-no-work/lander/token` (mode `600`), copy `examples/team/lander.json` next to your team `config.json`, copy `examples/team/systemd/dnw-team-lander.{service,timer}` to `~/.config/systemd/user/` and run `systemctl --user enable --now dnw-team-lander.timer`. Details and the evidence it accepts: [docs/team.md#lander](docs/team.md#lander).

`team-deps` reviews the open Dependabot PRs overnight (patch and minor bumps whose head commit is 3 days old, green checks) with a fresh Opus reviewer and, after a PASS on the exact head and a READY from `land.sh`, runs the label and the pinned merge it printed. It uses the team config's scope and your own `gh` login, and you enable the systemd timer in `examples/team/systemd/` yourself: [docs/team.md#dependabot-prs](docs/team.md#dependabot-prs).

## Install

1. Clone and run the installer:

   ```bash
   git clone https://github.com/nathan-iel-tran/do-no-work ~/Github/do-no-work  # public-safety: allow (public repo URL)
   cd ~/Github/do-no-work && ./install.sh
   ```

2. Merge `hooks`, `permissions` and `statusLine` from [`claude/settings.example.json`](claude/settings.example.json) into `~/.claude/settings.json`. The installer never touches it.
3. Run `dnw-doctor` to check the install.

Windows, flags, packages and the personal overlay: [docs/install.md](docs/install.md).

Every guard deny or ask is logged to `~/.claude/guard-log.jsonl` (hashed command, no raw text). `dnw-guard-stats` shows which guards fire most: [docs/hooks.md](docs/hooks.md#decision-log).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/install-dark.svg">
  <img src="docs/diagrams/install.svg" alt="Install map: install.ps1 and install.sh place home config, bin scripts, Claude config, the drive engine, upstream skills and dependencies; settings merge and the diagram-design plugin are manual">
</picture>

## Docs

| Page | What's in it |
|---|---|
| [Catalogue](docs/REFERENCE.md) | Every hook, command, skill, script and config file, one line each |
| [Hooks](docs/hooks.md) | Guard, gate and context hooks |
| [Commands](docs/commands.md) | `/log`, `/prune`, `/test`, `/review-pr`, `/deploy`, `/hc`, `/rollback` |
| [Skills and agents](docs/skills.md) | `autobuild`, `backlog`, `call`, `floor`, `hookify`, `land`, `research`, `tighten`, `wanderlog`, `reviewer`, `implementer`, `investigator`, `general-purpose` and `Explore` (replace the built-ins of those names), `ui-designer`, `design-reviewer`, `chief`, `chief-answer`, `designer`, `eng`, `librarian`, `miner`, `mechanic`, `security` |
| [Scripts](docs/scripts.md) | `bin/` CLI scripts (including `pr-preflight`, the builder's pre-push checks), repo scripts and installers |
| [Config and CI](docs/config.md) | Settings example, templates, CI workflows |
| [Install](docs/install.md) | Install steps, what lands where, personal overlay |
| [Software team](docs/team.md) | Chief, engineers, librarian, correction miner and security auditor: setup, labels, scheduler, security model |
| [Operations](docs/operations.md) | PR format, changelog, new repos, CI review, secrets, tests |
| [Diagrams](docs/diagrams.md) | Every diagram in one place: workflow, guardrails, session start, autobuild, software team, install |
| [Workflow research](docs/workflow-research.md) | What was adopted and what to try next |

## License

MIT. See [LICENSE](LICENSE).
