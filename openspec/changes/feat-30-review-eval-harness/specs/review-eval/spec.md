## ADDED Requirements

### Requirement: Dataset stays out of the repository
`review-eval` SHALL keep every mined case, cache entry, run and score under `REVIEW_EVAL_HOME` (default `~/.cache/review-eval`) and SHALL never write them under the checkout it runs from. The repository SHALL hold only the tool, its tests and synthetic fixtures.

#### Scenario: Default location
- **WHEN** `mine` runs with `REVIEW_EVAL_HOME` unset
- **THEN** cases are written under `~/.cache/review-eval/dataset/` and the checkout has no new file

#### Scenario: Override
- **WHEN** `REVIEW_EVAL_HOME` names a directory
- **THEN** the dataset, cache and runs are all under it

### Requirement: Recall set from reverts
`review-eval mine` SHALL read a repo list from `--repo owner/name[=path]` (repeatable) or `--repos-file` (one `owner/name[=path]` per line, default `FLEET_FILE`, else `~/.config/do-no-work/fleet.txt`), resolve each clone from the path, else by matching `origin` of the directories under `REVIEW_EVAL_CLONES` (default `~/Github`), and skip a repo with no clone, printing `no_clone`. For each merged PR whose title or merge commit subject starts with `Revert "`, or whose merge commit message has a line `This reverts commit <sha>`, it SHALL resolve the reverted PR from, in order, `Reverts owner/name#N` in the PR body, `This reverts commit <sha>` in the merge commit message resolved through the merge-commit map, and the last `(#N)` in the title. A revert whose target is unknown, not merged earlier or not squash-merged SHALL be skipped with a reason, and a repo given with no clone SHALL be reported as `no_clone` and skipped; when no repo can be mined the command SHALL exit 1. Each resolved revert SHALL produce a `high` confidence defect on the reverted PR whose description is the revert's stated reason, else `Reverted: <target title>` with `reason_stated` false.

#### Scenario: Body reference
- **WHEN** a revert PR body says `Reverts example/widget#2`
- **THEN** PR 2 gets a defect of kind `revert` and confidence `high`

#### Scenario: Commit message fallback
- **WHEN** the body has no reference and the merge commit says `This reverts commit <sha>` for PR 2's merge commit
- **THEN** PR 2 gets the defect

#### Scenario: Ordinary PR title
- **WHEN** the PR title is `chore: undo add other` but its merge commit subject is `Revert "add other" (#6)`
- **THEN** it is treated as a revert

#### Scenario: Title fallback
- **WHEN** neither the body nor the commit message names the target and the title is `Revert "feat: x (#2)"`
- **THEN** PR 2 gets the defect

#### Scenario: Unresolvable revert
- **WHEN** no rule finds a merged earlier target
- **THEN** no case is written and the skip reason is counted in the manifest

### Requirement: Recall set from fix PRs
For each merged PR that is not a revert and whose title starts with `fix`, `hotfix` or `bugfix` (after any leading `[ticket]` tokens, or carries a `[fix]` tag) or whose merge adds a `changelog.d/fix-N.md`, `mine` SHALL diff it against its first parent with whitespace and blank-line changes ignored, drop files that are docs, tests, changelog fragments or lockfiles, and blame the old side of each hunk at the parent with `-w -M`. Hunks with no old lines SHALL blame the lines on either side and mark the location `inserted`. Blamed commits SHALL map to PRs through the merge-commit map. A PR SHALL be an introducing PR when it merged before the fix, within `--max-days` (default 90) of it, is not the fix itself and has at least half the blamed lines of the PR with the most. A fix PR over `--max-fix-lines` (default 400) changed source lines (files that are not docs, tests, changelog fragments or lockfiles) SHALL be skipped, and so SHALL a defect spread over more than `--max-locations` (default 12) ranges. Fixes with removed or changed lines SHALL have confidence `medium`, insertion-only fixes `low`. The default recall set SHALL include `--min-confidence medium` and up. The defect description SHALL be the fix PR's changelog fragment line when present, else its title without ticket and type prefix.

#### Scenario: Fix blames to an earlier PR
- **WHEN** PR 3 `fix: off by one` changes a line that PR 1 added
- **THEN** PR 1 has a `medium` defect whose location is that line in PR 1's head

#### Scenario: Window
- **WHEN** the fix merged more than `--max-days` after the blamed PR
- **THEN** no defect is recorded for it

#### Scenario: Attribution share
- **WHEN** a fix touches 8 lines from PR 1 and 2 lines from PR 4
- **THEN** only PR 1 gets a defect

#### Scenario: Docs and tests ignored
- **WHEN** a fix only changes a README, a test file or a lockfile
- **THEN** it produces no defect

#### Scenario: Diffuse defect
- **WHEN** a fix's lines map to more than 12 separate ranges of the introducing PR
- **THEN** no defect is recorded for it and `diffuse_defect` is counted

#### Scenario: Insertion-only fix
- **WHEN** a fix only inserts lines next to lines PR 1 added
- **THEN** PR 1 gets a defect with confidence `low`, excluded from the default set

### Requirement: Defect location on the introducing head
`mine` SHALL record for each case `repo`, `pr`, `base_sha` (merge base of the head and the merge commit's first parent), `head_sha`, `merge_sha`, size, and per defect a list of `{path, start_line, end_line}` in the head's file versions. Lines blamed to a PR's merge commit SHALL be remapped to the head by diffing the head against that commit; a line inside a changed hunk SHALL map to that hunk's head range and be marked approximate. A location that does not overlap the new-side hunks of the PR's own diff SHALL be dropped, and a defect with no location left SHALL be skipped with `outside_head_diff`. A head missing from the clone SHALL be fetched from `refs/pull/N/head`; one that cannot be fetched SHALL skip the case with `head_unavailable`.

#### Scenario: Base drift
- **WHEN** main gained lines at the top of the file between the PR's base and its merge, so the merge commit's line numbers differ from the head's
- **THEN** the recorded location uses the head's line numbers

#### Scenario: Head fetched
- **WHEN** the clone does not have the PR head
- **THEN** it is fetched from `refs/pull/N/head` before the base is computed

### Requirement: Precision set
`mine --precision N` SHALL select up to N merged PRs that are at least `--min-age-days` (default 90) old, are not bot-authored, change 10 to 1500 lines across at least one non-doc file, and are not the target of any revert or fix at any confidence within `--max-days`. It SHALL order candidates by a stable hash of repo and number and round-robin across repos.

#### Scenario: Fixed PR excluded
- **WHEN** PR 1 has a fix within the window
- **THEN** it is not in the precision set

#### Scenario: Too young
- **WHEN** a PR merged 10 days ago
- **THEN** it is not in the precision set

#### Scenario: Stable selection
- **WHEN** `mine` runs twice on the same inputs
- **THEN** the same cases are selected and every case file is byte-identical

### Requirement: Cached, rate-limit-aware mining
`mine` SHALL cache gh list responses for `REVIEW_EVAL_CACHE_TTL` seconds (default 43200) and blame results by fix commit, so a rerun makes no gh call and no blame. Before the first gh call for a repo it SHALL read `gh api rate_limit` and, when fewer than 200 calls remain, wait for the reset if it is within `REVIEW_EVAL_MAX_WAIT` seconds (default 900), else exit 75 naming the reset time. It SHALL write `manifest.json` with counts per repo, kind, confidence and skip reason.

#### Scenario: Warm cache
- **WHEN** `mine` runs a second time within the TTL
- **THEN** the fake gh sees no `pr list` call

#### Scenario: Low quota
- **WHEN** `rate_limit` reports 10 remaining and a reset within the wait limit
- **THEN** `mine` waits, then continues

#### Scenario: Quota too far away
- **WHEN** the reset is beyond `REVIEW_EVAL_MAX_WAIT`
- **THEN** `mine` exits 75 before any list call, naming the time to the reset

### Requirement: Reviewer adapter
`review-eval reviewer <spec>` SHALL print one JSON object for the reviewer at `main`, `workflow:<git-ref>` (read with `git show` from this checkout) or `file:<path>`: the prompt template with `{{PR}}`, `{{REPO}}`, `{{BASE_REF}}` and `{{FENCE}}`, the model, max turns, allowed and disallowed tools, JSON schema, `fenced_inputs`, and the source ref and blob sha. It SHALL take the prompt and `claude_args` from the `anthropics/claude-code-action` step and the input defaults from `workflow_call`, and SHALL fail naming any other `${{ }}` expression.

#### Scenario: Current workflow
- **WHEN** the workflow's prompt uses the pull request number, repository and base ref
- **THEN** the template has the placeholders and no `${{`

#### Scenario: Fenced inputs
- **WHEN** the prompt mentions `UNTRUSTED-DATA`
- **THEN** `fenced_inputs` is true

#### Scenario: Unknown expression
- **WHEN** the prompt contains `${{ secrets.X }}`
- **THEN** the command exits non-zero naming it

#### Scenario: Both finding shapes
- **WHEN** a result has string findings `src/a.sh:12 off by one`, or object findings with `path`, `start_line`, `end_line` and `severity`
- **THEN** both normalise to located findings, and string findings are `important` only under verdict BLOCK

### Requirement: Isolated replay
`review-eval run --reviewer <spec> [--set recall|precision] [--limit N] [--runs N] [--run-id ID] [--model M] [--timeout S] [--budget USD]` SHALL, per case, build a fresh repository containing only the history reachable from the case's head and base, with `refs/remotes/origin/<base_ref>` at the base and the head checked out detached, run `claude -p` there with the reviewer's prompt, flags and schema (`--restricted`, `--permission-prompts none`, `--max-turns`, `--max-budget-usd`, a wall-clock limit), `--runs` times (default 3), and record per run the status, normalised findings, turns, tokens, cost and wall seconds. A run SHALL be `ok`, `no_output` (a cap was reached or the output was invalid; scored as a miss) or `infra` (timeout, crash or rate limit; excluded and reported). A finished run SHALL be skipped when the same `--run-id` is used again. A rate limit SHALL stop the run with exit 75 and the resume hint.

#### Scenario: No later history
- **WHEN** the case's repository has later commits and refs
- **THEN** the replay repository has exactly the head and base objects' ancestry and no other ref

#### Scenario: Original diff
- **WHEN** the reviewer runs `git diff origin/<base_ref>...HEAD` in the replay repository
- **THEN** it shows the PR's diff as GitHub showed it

#### Scenario: Caps
- **WHEN** the shimmed `claude` exceeds the wall-clock limit
- **THEN** the run is `infra` with `timeout` and the others continue

#### Scenario: Resume
- **WHEN** the same run id is started again
- **THEN** finished runs are not repeated

### Requirement: Judged scoring
`review-eval score --run-id ID [--judge-model M]` SHALL treat a finding as a candidate for a defect only when it is located, on the same path as one of the defect's locations and within 10 lines of it, and SHALL send each (case, run, defect) with candidates to one judge `claude -p` (no tools, an empty working directory, strict JSON schema) that returns which candidate indices describe the same underlying problem. It SHALL skip the judge when there is no candidate, reject answers naming a non-candidate, retry once, then mark the defect `unscored`, and cache answers by prompt hash.

#### Scenario: Out of range
- **WHEN** the only finding is 11 lines past the defect
- **THEN** the defect is not covered and the judge is not called

#### Scenario: Same place, different problem
- **WHEN** a finding is in range and the judge returns no covering index
- **THEN** the defect is not covered

#### Scenario: Covered
- **WHEN** a finding is in range and the judge names it
- **THEN** the defect is covered, and covered by an important finding only if that finding is important

#### Scenario: Bad judge output
- **WHEN** the judge returns an index that is not a candidate twice
- **THEN** the defect is `unscored` and does not count as a miss

### Requirement: Recall report and labelling sheet
`review-eval report --run-id ID` SHALL print recall by defect: overall, by PR-size bucket (`<100`, `100-299`, `300-999`, `1000+` changed lines), by repo and by kind, each as covered over scorable with `recall_any` and `recall_important`. With more than one run it SHALL give the per-run recall, its mean and sample standard deviation, and the share of defects caught in any run and in every run. It SHALL report run health (ok, no_output, infra), tokens, cost and wall time, and findings per run. `review-eval sheet --run-id ID` SHALL write a CSV and a markdown sheet of every important finding on precision-set runs with the PR link, location, text, evidence and empty `label` and `notes` columns, and SHALL NOT compute precision.

#### Scenario: Variance
- **WHEN** three runs cover 2, 3 and 3 of 4 defects
- **THEN** the report shows per-run recall 0.50, 0.75, 0.75, mean 0.67 and standard deviation 0.14

#### Scenario: Buckets
- **WHEN** defects sit on PRs of 40, 250 and 1200 changed lines
- **THEN** they land in `<100`, `100-299` and `1000+`

#### Scenario: Infra runs excluded
- **WHEN** one run is `infra`
- **THEN** it is not in the recall denominator and appears in run health

#### Scenario: Sheet
- **WHEN** a precision run has two important findings and one nit
- **THEN** the sheet has two rows with an empty `label`
