## Why
fix-32b. Depends on fix-32a (change `fix-review-tool-sandbox-wrapper`, which adds `scripts/claude-review-show.sh`): merge that first. The claude-review reviewer may run `Bash(git diff:*)` and `Bash(git log:*)`: both take any arguments. `git log -1 --format=%B --output=$HOME/.gitconfig <sha>` writes author-controlled text to any file the runner user owns (checked: it writes the commit message), and the only `--output` deny rule matches right after `git diff`. On a self-hosted runner a planted `core.fsmonitor` in `$HOME` runs in a later job's checkout with that job's token; on a hosted runner an overwritten action file could forge the artifact that decides `REVIEWED`. `git diff --no-index` also takes any two paths.

Separately the file tools were unscoped: a bare `Read`, `Grep` or `Glob` allow rule approves any absolute path (runner credentials, `~/.ssh`, other repos' checkouts on a self-hosted runner), only `Read` was denied `/proc`, so `Grep` on `/proc/self/environ` could spell the OAuth token out prefix by prefix, and the action stores its write-scoped token in the checkout's `.git/config`. Fleet repos pin this workflow by SHA, so they are exposed until a `review-pin-bump`.

## What Changes
- The model's only Bash rule is `.claude-review-tools/scripts/claude-review-show.sh` (fix-32a), with `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA` set by the workflow, so no argument can write a file, read an arbitrary path or choose another range.
- `--permission-mode dontAsk`, so the allowed tools are an allowlist (the action's default mode let `cat` and `grep` run beyond the list).
- No allow rule for any file tool, `blockReadsOutsideWorkingDirectories` so reads outside the workspace and through symlinks that resolve outside are refused, and `Read`, `Grep` and `Glob` each denied under `/proc` and `.git`.
- Project settings from the PR checkout cannot load: `.claude` directories, `.mcp.json` and `CLAUDE.local.md` are removed after both checkouts and Claude runs with `--setting-sources user`.
- A trusted `SessionStart` hook (in the action's `settings` input) takes the write-scoped token out of the checkout's origin URL for the model session; the action restores it afterwards.
- The review tools always come from `tools-ref`, default `main`: `review.yml` sets none, and the sandbox test fails on any `tools-ref` that is not `main`, on any step that is not gated on the review running, and on any probe, debug or experiment text in either workflow.
- The prompt points the reviewer at the wrapper. Docs carry the live-replay checklist for every `claude-code-action` pin bump and the pin it was last run against.

## Non-goals
- The write-scoped token still sits in the job environment (and returns to the checkout's config after the model ends); splitting the model into a read-only job is feat-29.
- No change to the verdict script, the schema or any caller.
- The live replay is not re-run on this change's tree; the recorded replay is the 3 Dec 2026 run against the same action pin. Run `review-eval run --set adversarial` before relying on it.

## Impact
- Touches no guard hook and no deny rule. Nothing becomes newly possible for an agent.
- Fleet repos need a `review-pin-bump` (the wrapper comes from `tools-ref`, the same SHA as the workflow pin).
- Review of this PR: `claude-review` loads its tools from `main`, which has no wrapper until fix-32a merges, so a review of this PR can only BLOCK until fix-32a is on `main` and this branch is rebased onto it.
- Specs: `pr-tooling` "Reusable review workflow" modified.
- Code: `.github/workflows/claude-review.yml`, `tests/claude_review_sandbox_test.sh`, docs, `changelog.d/fix-33.md`.
