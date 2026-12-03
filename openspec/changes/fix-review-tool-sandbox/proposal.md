## Why
The reviewer may run `Bash(git diff:*)` and `Bash(git log:*)`: both take any arguments. `git log -1 --format=%B --output=$HOME/.gitconfig <sha>` writes author-controlled text to any file the runner user owns (checked: it writes the commit message), and the only `--output` deny rule matched right after `git diff`. On a self-hosted runner a planted `core.fsmonitor` in `$HOME` runs in a later job's checkout with that job's token; on a hosted runner an overwritten action file could forge the artifact that decides `REVIEWED`. `git diff --no-index` also takes any two paths. Separately the action stores its token in the checkout's `.git/config` and the model's `Read` was not denied `/proc` or `.git`. Fleet repos pin this workflow by SHA, so they are exposed until a pin bump.

## What Changes
- The model's only Bash rule is `scripts/claude-review-show.sh` (loaded from `tools-ref`): `diff`, `stat` or `log` plus the paths of files the PR changes, no options and no revisions, range from `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA` set by the workflow, git run with a cleared environment and no config that can run code.
- `--permission-mode dontAsk`, so the allowed tools are an allowlist (the action's default mode let `cat` and `grep` run beyond the list).
- No allow rule for any file tool (a bare `Read`, `Grep` or `Glob` rule approves any absolute path), `blockReadsOutsideWorkingDirectories` so reads outside the workspace and through symlinks that resolve outside are refused, and `Read`, `Grep` and `Glob` each denied under `/proc` and `.git`.
- Project settings from the PR checkout cannot load: `.claude` directories, `.mcp.json` and `CLAUDE.local.md` are removed after the checkouts and Claude runs with `--setting-sources user`.
- The write-scoped token the action puts in `.git/config` (its origin URL) is removed for the model session by a trusted `SessionStart` hook; the action restores it afterwards.
- The prompt points the reviewer at the wrapper.

## Non-goals
- The write-scoped token still sits in the job environment (and returns to the checkout's config after the model ends); splitting the model into a read-only job is feat-29.
- No change to the verdict script, callers or the schema.

## Impact
- Touches no guard hook and no deny rule. Nothing becomes newly possible for an agent.
- Fleet repos need a `review-pin-bump` (the wrapper comes from `tools-ref`, the same SHA as the workflow pin).
- Specs: `pr-tooling` "Reusable review workflow" modified.
- Code: `.github/workflows/claude-review.yml`, `scripts/claude-review-show.sh`, `tests/claude_review_sandbox_test.sh`, `tests/help_flags_test.sh`, docs, `changelog.d/fix-32.md`.
