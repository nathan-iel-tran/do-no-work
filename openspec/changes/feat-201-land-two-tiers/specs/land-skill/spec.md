## ADDED Requirements

### Requirement: Two-way merge rule
`land.sh check` SHALL merge automatically or ask the owner. A PR whose paths, branch and workflow analysis are all tier auto SHALL need no intent card and no owner reply whatever its number of files, and SHALL answer `READY <sha>` once the checks are green and a full-diff PASS on the exact head exists. A PR of tier veto or hold SHALL ask: it SHALL need an intent card with the owner's go, a review PASS on the head (an `independent-review` status or a valid `--verdict`; the CI `REVIEWED` label never counts), and then SHALL answer `HOLD-WAIT <url>` (exit 6) until an approver's `yes` reply for the current head was created after the PASS. With no approvers it SHALL answer `NEEDS-OWNER <tier> <url>: ...` (exit 4). No PR SHALL become READY because time passed: there SHALL be no veto window, no `VETO-WAIT` answer, no `veto: ready at` line and no clock read. A card with an owner `no` or `veto` reply SHALL still refuse the PR whatever its tier. Red, pending, blocked, unreviewed and moved heads, the reviewer, prior-findings and head-pin rules SHALL be refused as before. This requirement SHALL replace the clauses of "Intent card and owner reply" that make a PR of more than 3 files need an intent card, and of "Review evidence, veto timer and hold yes" that make a veto PR wait 12 hours (the veto timer, `VETO-WAIT` and the `veto: ready at` line); a veto PR is answered as a hold PR is. A go'd card's `Files` SHALL still bound any PR that has one.

#### Scenario: Large auto PR
- **WHEN** a PR changes 12 tier-auto files, every check is green, a full PASS names the head, and it has no card
- **THEN** the last line is `READY <sha>`

#### Scenario: Guard path asks
- **WHEN** a PR changes a path that was tier veto, has a go'd card and a PASS older than 12 hours, and no `yes`
- **THEN** the last line is `HOLD-WAIT <url>` and the exit status is 6

#### Scenario: No approvers
- **WHEN** a PR changes a guard path and the policy has no approvers
- **THEN** the last line is `NEEDS-OWNER veto <url>: ...`

### Requirement: Test files are not sensitive by name
A path SHALL be exempt from the built-in hold names only when all of these hold: its basename is `*_test.sh`, `*_test.py`, `*_test.go`, `test_*.py`, `*.test.{ts,tsx,js,jsx,mjs,cjs}` or `*.spec.{ts,tsx,js,jsx}`; it sits under a `tests/`, `test/` or `__tests__/` directory; no directory of the path, at any depth, matches a hold name (a name that ends a pattern, such as `.env` or `.key`, counts for every directory, not only the last), and every built-in hold name that matches the whole path also matches the file name alone; and it matches none of the deny list: any path with a `github`, `hooks`, `githooks`, `husky`, `claude`, `fixture`, `testdata`, `snapshot` or `workflow` segment or name part (each word matches anywhere in the path: in any directory name or the file name, at its start, middle or end, in any case, after a leading dot), or a name containing `land`, `review`, `guard`, `gate`, `hook`, `autonomy`, `policy`, `merge`, `sandbox`, `block_secrets`, `block-secrets`, `approver`, `pr_size`, `pr-size`, `team_`, `team-`, `app_token`, `app-token` or `deny`. A test file the built-in names did not make hold before (for example `tests/land_test.sh`) stays tier auto, as before. The exemption SHALL NOT apply to the policy's `owner_only` or `human_floor`, nor to any veto name. A renamed file SHALL be judged on both its new and its previous path. Anything not clearly a test file SHALL ask. This requirement SHALL replace the "Merge tiers" clause that names tests as tier auto only when the built-in hold names do not match, for the files above.

#### Scenario: Test named for a sensitive word
- **WHEN** `classify` runs on `tests/auth_test.sh`, `src/__tests__/token.test.ts` and `tests/login.spec.js`
- **THEN** each prints auto

#### Scenario: Dodge attempts
- **WHEN** `classify` runs on `tests/token_helper.sh`, `bin/auth_test.sh`, `tests/fixtures/credentials_test.py`, `tests/auth/login_test.sh`, `tests/push_guard_test.sh`, `tests/block_secrets_test.sh` and `tests/team_app_token_test.sh`, `tests/github_token_test.sh`, `tests/claude_auth_test.sh`, `tests/husky_token_test.sh`, `tests/github-app/token_test.sh`, `.claude-plugin/tests/token_test.sh`, `tests/team-token_test.sh`, `tests/app-token_test.sh` and `tests/prod.env/sub/secret_test.sh`
- **THEN** none prints auto
- **AND** a PR that renames `claude/hooks/push-guard.py` or `src/auth/login.py` to `tests/x_test.py` asks, because the previous path counts
