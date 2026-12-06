## 1. Tests first
- [x] 1.1 `tests/claude_review_policy_test.sh`: tier per file and per PR (defaults, T0 docs, T2 globs, CLAUDE.md stays T2, policy from the base ref and not the PR head, additive policy, invalid policy fails closed), skip classification, hunk ranges
- [x] 1.2 `tests/claude_review_ledger_test.sh`: ledger from a fake execution file (read, diff_seen, unseen, truncated result, error result, relative paths), missing and unparseable logs, comment coverage line
- [x] 1.3 `tests/claude_review_verdict_test.sh`: outcomes (clean T1 labels, T0 labels, T2 never labelled, important blocks, nit and pre_existing do not, out-of-diff dropped and reported, size cap, review-config change, incomplete ledger, malformed findings, parse and job failure, head moved, needs-human created when missing, REVIEWED removed), comment content, ledger artifact written
- [x] 1.4 `tests/claude_review_inputs_test.sh`: fenced files, per-run fence, hostile body stays inside the fence (lands with feat-29a)
- [x] 1.5 `tests/claude_review_prompt_test.sh` and `tests/claude_review_workflow_test.sh`: findings schema without `verdict`, fence and no-override language, job permissions (no write token in `analyze`), `review` job runs after a failed `analyze`, trusted scripts from `tools-ref`, ledger artifact keyed by head SHA
- [x] 1.6 `tests/hooks_test.sh`: post-pr-create advice mentions `needs-human`
## 2. Code
- [x] 2.1 `scripts/claude-review-lib/{policy,ledger,findings,render}.sh` and `scripts/claude-review-verdict.sh`
- [x] 2.2 `scripts/claude-review-inputs.sh` (lands with feat-29a)
- [x] 2.3 `.github/workflows/claude-review.yml`: three jobs, new schema and prompt
- [x] 2.4 `.github/review-policy.json` for this repo
- [x] 2.5 `claude/hooks/post-pr-create.sh` advice text
## 3. Docs
- [x] 3.1 `docs/config.md` (workflow, policy file, labels), `docs/scripts.md`, `docs/REFERENCE.md`, `docs/operations.md`, `README.md` if it names the verdict
- [x] 3.2 `changelog.d/feat-29.md`, `TODO.md`, `PLAN.md`
- [x] 3.3 `openspec validate feat-29-review-policy-in-code --strict` and `openspec validate --all --strict`
## 4. Hostile-PR hardening (independent review findings)
- [x] 4.1 Tests that replay each attack, red before and green after: `-diff` attribute and size cap, command-prefix and author-written header coverage, partial and deletion-blind Reads, symlink and case T2 dodges, retarget and author-chosen base, out-of-diff escalation, token in git's environment, input symlinks (`tests/claude_review_{verdict,ledger,policy,outcome,inputs,workflow,prompt}_test.sh`)
- [x] 4.2 `scripts/claude-review-lib/{git.sh,diff-parse.jq}`, hunk-level coverage in `exec-log.jq` and `ledger.jq`, `POLICY_REV` and `EXPECTED_BASE_REF`, token handling in `claude-review-verdict.sh`, recreated input directory in `claude-review-inputs.sh`
- [x] 4.3 Workflow: wipe step per job, token only on the verdict step, policy from the default branch, `edited` trigger in `review.yml` and the caller template, `dontAsk`, `Read` denied under `/proc`
- [x] 4.4 Spec deltas, design and docs updated; `openspec validate --all --strict`
- [x] 4.7 Settings and token on disk: PR `.claude`, `.mcp.json` and `CLAUDE.local.md` removed after the checkouts, `--setting-sources user`, a trusted `SessionStart` hook that takes the token out of the origin URL, in-workspace symlink replay, live-replay record per action pin (`docs/operations.md` and a workflow test)
- [x] 4.6 Tool scope: no file-tool allow rules, `blockReadsOutsideWorkingDirectories`, Grep and Glob denied `/proc` and `.git`, `scripts/claude-review-collect.sh` (findings redacted, execution facts instead of the raw log), PEM and base64 redaction, `EXECUTION_FACTS_FILE` (`tests/claude_review_collect_test.sh`, workflow and verdict suites)
- [x] 4.5 Tool sandbox: `scripts/claude-review-show.sh` as the only Bash rule, `Read(.git/**)` and `Grep(.git/**)` denied, wrapper-only coverage credit, token-shape redaction, no coverage for Read lines over 2000 characters (`tests/claude_review_show_test.sh` and the verdict, ledger, outcome and workflow suites)
