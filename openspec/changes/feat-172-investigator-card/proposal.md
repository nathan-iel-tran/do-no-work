## Why
On 26 Dec 2026 seven Opus `general-purpose` "investigator" agents each measured a lane and handed fixes to Sonnet builders spawned in the background.

- A sub-agent cannot idle while a background child runs: when it ends a turn the harness tells it to hand back at once. All 7 handed back before their builders finished, which left 18 builders with no parent for the main session to collect (32 forced hand-backs in the session).
- Two tried a scheduled reminder or reading the builders' output files first: 105 such polls, 3.0 h in a week.
- Each lane needed a 2 to 6 KB hand-written brief restating the same rules.
- There is no card for this role.

## What Changes
- **`investigator`** (`claude/agents/investigator.md`): an opus agent with Read, Glob, Grep, Bash, Write and `Agent(implementer, reviewer)`. It measures a lane or a question read-only, ranks findings by saving, and hands each fix to an `implementer` in the foreground, every builder of a batch in one message, never in the background and never waiting with `sleep`, a reminder, Monitor or an output file. Each builder gets its own worktree, branch and ID, files disjoint from the other builders and from open PRs. It runs a `reviewer` on a builder's `needs review` diff, re-reviews a follow-up builder's new head up to 3 review rounds per PR and lists an unpushed or unreviewed head in the PRs table, and hands back once as tables: findings, PRs, owner decisions. It never edits, commits, pushes, labels or merges.
- New capability spec `investigator-agent`.
- Docs (`docs/skills.md`, `docs/REFERENCE.md`, `README.md`, `docs/install.md`), tests in `tests/investigator_agent_test.sh`, `changelog.d/feat-172.md`.

## Non-goals
- No change to the `implementer` or `reviewer` cards, the autobuild skill or any hook.
- No installer change: both installers already place every `claude/agents/*.md` through the install manifest.

## Impact
- No guard hook, deny rule or `dnw-apply` alert file changes.
- The card's `Agent(implementer, reviewer)` allowlist applies when it runs as the main session; a spawned subagent may not be able to nest, so the card's foreground rule is a contract checked by the suite, not a measured rerun.
- Already-installed machines need only `dnw-apply`, then a restart of the Claude Code session.
