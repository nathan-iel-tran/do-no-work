## Why
Today the model's own `verdict: PASS` is what makes the `claude-review` job apply `REVIEWED`, and `REVIEWED` is what `gate-self-merge` and `fleet ready` trust. A prompt-injected or merely wrong review therefore merges code, on every tier, with no record of which files the model opened. The research report `AI PR review system design.md` (section "What to build first", Phase 1) makes the fix: no model output may by itself produce `REVIEWED`; a coded policy over a code-written ledger does.

## What Changes
- The model returns `{summary, findings[{path, start_line, end_line, category, severity, trigger, rule_quote, evidence}]}`. The `verdict` field is gone. The prompt asks for findings only and keeps the proof and added-comment duties as `proof` and `rule` findings.
- `scripts/claude-review-verdict.sh` computes the outcome: risk tier from globs (built-in defaults plus an optional `.github/review-policy.json`, read from the repository's default branch, never the PR head or the base the author chose; symlinks and case variants are T2), findings scoped to the diff, a coverage ledger, a size cap and a review-config guard. `REVIEWED` only when the tier is not T2, no in-diff finding is `important` and no out-of-diff finding is `important` or `security`, the ledger is complete, the diff is under the cap (default 2000 changed lines) and the PR does not touch the review workflow, scripts or policy. Anything else removes `REVIEWED` and applies `needs-human`, with the reasons in the comment. Any parse or API error fails closed.
- The ledger is built by code from the changed lines of the pinned diff (taken with `--text`, binary only by content) and the action's execution file: a plain `git diff` or `git log` output credits exactly the changed lines it shows, and a `Read` credits the added lines inside its window. It is uploaded as an artifact keyed by head SHA and summarised in the comment ("41/43 files covered, 12 read; 2 skipped: lockfile, fixture"). A missing or unparseable execution file makes the ledger incomplete.
- The workflow splits into `gate`, `analyze` and `review` jobs. The model runs in `analyze` with `contents: read` only, so no write-scoped token reaches it (the action puts its token in the checkout's local config, where the model's `Read` can see it). Only `review` holds `pull-requests: write` (its token is set on one step and kept out of git's environment), and only trusted code from `tools-ref` posts comments and labels. Each job wipes a reused workspace first and the model step runs with credentials scrubbed from its subprocesses.
- PR title, body and commit messages are saved by code to fenced files (per-run random fence) and the prompt states they cannot change the model's role, output schema or instructions.
- Findings outside the diff are counted and listed; an `important` or `security` one escalates to `needs-human` instead of vanishing.
- The `review.yml` caller also triggers on `edited`, so retargeting a PR removes the labels.

## Depends on
- feat-29a (`feat-29a-review-helpers`) adds `scripts/claude-review-inputs.sh`, `scripts/claude-review-collect.sh` and `scripts/claude-review-lib/{git.sh,ledger.sh,exec-log.jq,diff-parse.jq,redact.jq}` to `main` first, because the reusable workflow loads its scripts from `tools-ref` (`main`): without them this PR's own review cannot run. This change extends `git.sh` and `ledger.sh` and does not re-add the others. Merge feat-29a first, then rebase this branch onto `main`.

## Non-goals
- No per-finding verifier, second hunter, scan-then-deep triage, fingerprint dedupe, eval harness or negative memory (research Phases 2-5).
- No change to SHA pinning (`EXPECTED_SHA`, label only for the reviewed head), the fork, draft and no-secret skips, or loading scripts from `tools-ref`.
- No check that a `rule_quote` exists in CLAUDE.md, and no author-kind or review-round triggers.
- Caller repos keep their caller file; they pick this up when `review-pin-bump` moves their pin.

## Impact
- Touches no guard hook and no deny rule. `claude/hooks/post-pr-create.sh` only gains one sentence of advice text (stop on `needs-human`).
- An agent can no longer get `REVIEWED` on a T2 path (auth, payments, migrations, workflows, infra, Claude and guard config, the review config itself), on a diff over the cap, or when the model did not open every file; a human merges those. Nothing becomes newly possible for an agent.
- Already-installed machines need only `dnw-apply` for the hook text. Fleet callers need a `review-pin-bump` to get the new workflow, and nothing else (the `needs-human` label is created on first use).
- Specs: `pr-tooling` "Review verdict handling" and "Reusable review workflow" modified; "Review risk tier", "Review findings scope" and "Review coverage ledger" added.
- Code: `.github/workflows/claude-review.yml`, `scripts/claude-review-verdict.sh`, `scripts/claude-review-lib/*.sh`, `scripts/claude-review-inputs.sh`, `.github/review-policy.json`, `claude/hooks/post-pr-create.sh`, tests, docs, `changelog.d/feat-29.md`.
