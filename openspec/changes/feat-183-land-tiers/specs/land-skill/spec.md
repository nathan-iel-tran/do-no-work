## MODIFIED Requirements

### Requirement: Land check
`land.sh check <owner/repo> <pr> [--verdict <file>]` SHALL read the PR's head sha, state, draft flag, labels, status check rollup, merge state, head and base branch, the PR's comments and commit statuses, and every changed file with its renamed-from path, and SHALL NOT label, comment, post a status or merge. After the `head:` line it SHALL print `tier: auto|veto|hold (<reasons>)`. Its last output line SHALL be one of `READY <sha>` (exit 0), `REFUSED: <reasons>` (exit 1), `NEEDS-REVIEW <sha>` (exit 3), `NEEDS-CARD <tier> <url>: <reasons>` (exit 4), `VETO-WAIT <h>h <url>` (exit 5, preceded by the line `veto: ready at <ISO-8601 UTC>`) or `HOLD-WAIT <url>` (exit 6); a usage or `gh` error SHALL exit 2.

It SHALL refuse when the PR is not open, is a draft, has no checks on its head, has any check that is not completed, or has any check whose conclusion is not success, neutral or skipped. A cancelled check SHALL NOT count when a check with the same name and workflow succeeded. It SHALL refuse when the merge state is anything but `CLEAN`, `HAS_HOOKS` or `BEHIND`.

The repo lists SHALL be read from `.github/review-policy.json` on the PR's base branch, never its head; a missing file means the built-in lists only, and any other read or parse failure SHALL refuse. The policy keys `owner_only`, `owner_only_branches`, `land_allow`, `human_floor`, `first_party_owners` and `approvers` SHALL be arrays of strings and any other shape SHALL refuse; `land_allow` and `first_party_owners` SHALL have no effect on the tier. One leading `/` SHALL be stripped from each `owner_only`, `human_floor` and `land_allow` glob. The base branch SHALL be percent-encoded in the policy request.

#### Scenario: Red check
- **WHEN** one check on the head failed
- **THEN** the last line is `REFUSED:` and names the check, and the exit status is 1

#### Scenario: Auto PR with CI REVIEWED
- **WHEN** every check is green, the merge state is clean, every path is tier auto, the PR changes at most 3 files, no workflow file is changed and the newest `REVIEWED` label or unlabel event is a label by `github-actions[bot]`
- **THEN** the output lists `gh pr merge <pr> -R <owner/repo> --match-head-commit <sha>` and `land.sh after`, and the last line is `READY <sha>`

#### Scenario: land_allow is ignored
- **WHEN** the base policy lists `land_allow: ["src/**"]` and the PR changes `src/app.sh`
- **THEN** the tier line says `tier: auto`

### Requirement: Merge tiers
`land.sh check` and `land.sh classify <policy-file> <path>...` SHALL put every changed and renamed-from path in exactly one tier, and the PR SHALL take the highest tier of its paths, its branch and the workflow-weakening detector, ordered auto, veto, hold. `classify` SHALL print `<tier> <path>` for each path without calling `gh`, and SHALL NOT run the detector.

Tier hold SHALL be: paths of the policy's `owner_only`; built-in sensitive names (auth, login, session, token, secret, credential, password, jwt, crypto, encrypt, keychain and api-key names, the names `env`, `envrc`, `env.*`, `env-*`, `env_*` and `*.env`, `oauth`, `passwd` and `admin-key` names, `id_rsa`, `id_ed25519`, `id_ecdsa` and `id_dsa` keys, `.pem`, `.key`, `.p12`, `.p8`, `.pfx`, `.jks`, `.keystore`, `.gpg`, `.asc` and `.ppk` files, `kubeconfig` names, `.netrc`, `.npmrc`, `.pypirc`, `.pgpass`, `authorized_keys`, `known_hosts`, `.ssh/` paths, `*.tfvars`, runner compose and setup files, `*.plist`, `launchd/`, `launchagents/`, `launchdaemons/`, `systemd/`, `*.service`, `*.timer` and `*.socket`); data-deleting schema paths (`migrations/`, `alembic/versions/`, `db/migrate/` and `*.sql`); a file name containing a newline; a file list shorter than the PR's `changedFiles`, empty, or at the files API's 3000-file cap; and any `!` entry in `owner_only`, `owner_only_branches`, `land_allow` or `human_floor`.

Tier veto SHALL be: the policy's `human_floor`; a head branch matching `mechanic-fix-*`, `role-*` or the policy's `owner_only_branches`; every file under `claude/hooks/` except `team-chief-context.sh`, `team-context-budget.sh` and `compact-reinject.sh`, under a top-level `hooks/` or `home/`, or under `claude/rules.d/`, `githooks/`, `git-hooks/` or `husky/`; `pre-commit-config.yaml`, `lefthook.yml` and `lefthook.yaml`; names matching `settings*.json` or `managed-settings*`; names containing `-guard`, `_guard`, `guardrail`, `-gate`, `_gate`, `review-pass`, `review-policy`, `claude-review`, `sandbox`, `gitleaks`, `allowlist`, `allow-list`, `allow_list`, `egress` or `firewall`; `pf.conf`; `github/rulesets/*`, `github/settings.yml` and `codeowners`; `bin/team-lib.sh`, `bin/repo-bootstrap`, `bin/review-*`, `bin/dnw-apply`, `bin/callrec` and `bin/team-security`; every file under `skills/land/` except `claude/skills/land/evals/`. The policy's `human_floor` SHALL win over its `owner_only`, `owner_only` SHALL win over the built-in lists, and within the built-in lists veto SHALL win over hold.

Tier auto SHALL be every other path, including app code, tests, documentation, build config, lockfiles, `bin/team-*` scripts not named above, `claude/commands/`, agent cards, skills, and every workflow and local action (`.github/workflows/**`, `.github/actions/**`, any `action.yml` or `action.yaml`) that the `human_floor` and `owner_only` lists do not name and the detector does not bump; a file under `.github/actions/` that is not `.yml` or `.yaml` SHALL still be tier hold when it matches the built-in hold names. Paths and globs SHALL be compared lowercased, and the guard and sensitive comparisons SHALL also strip one leading dot per path segment.

#### Scenario: Classify
- **WHEN** `classify` runs with an empty policy on `bin/team-dispatch`, `claude/hooks/team-chief-context.sh`, `scripts/cloudflare-purge.sh`, `claude/hooks/push-guard.py`, `.github/workflows/review.yml`, `.github/workflows/ci.yml`, `src/auth/token.ts` and `migrations/001.sql`
- **THEN** it prints auto, auto, auto, veto, auto, auto, hold and hold for them in that order

#### Scenario: Incomplete file list
- **WHEN** the files API listed fewer files than the PR's `changedFiles`
- **THEN** the tier is hold

### Requirement: Workflow-weakening detector
For every changed file that is a workflow or local action (a path under `.github/workflows/` or `.github/actions/`, or any file named `action.yml` or `action.yaml`, compared in any case; a renamed-from path counts), `land.sh check` SHALL read its `patch` from the files API and SHALL bump the PR to tier veto when the file was removed or renamed, when `patch` is missing or empty, or when any added or removed line of the patch (the diff marker aside) matches one of these: a key `if`, `paths`, `paths-ignore`, `branches`, `branches-ignore` or `types`, each at the start of the line or after a character that is not a letter, digit, `_` or `-`, optionally quoted with `"` or `'`, optionally followed by blanks, then `:`; the text `continue-on-error`; a top-level `on` key (the line starts with `on`, optionally quoted, then `:`); the text `permissions`, `secrets:`, `id-token`, `pull_request_target` or `write-all`, or `reviewed`, `needs-human`, `review-pass` or `independent-review`, all in any case; a job-level `name:` (the line, after the marker, starts with exactly four spaces then `name:`). It SHALL also bump the PR when a removed line has the marker `-`, at least two spaces of indent, an optionally quoted name made of letters, digits, `_` and `-`, a `:`, and nothing after it but blanks or a `#` comment (a removed job key or other bare key). The tier line SHALL name the file and the triggers.

#### Scenario: Harmless workflow edit
- **WHEN** the patch of `.github/workflows/ci.yml` only changes a `run:` command
- **THEN** the tier is auto

#### Scenario: Weakened workflow
- **WHEN** the patch adds `continue-on-error: true`, or removes a job key
- **THEN** the tier is veto and the tier line names the file

### Requirement: Intent card and owner reply
A PR SHALL need an intent card when its tier is veto or hold, or when it changes more than 3 files. The current card SHALL be the newest PR comment by `created_at` whose body starts with the line `<!-- intent-card -->`; its `Files:` line SHALL be comma-separated globs matched with a shell `case` pattern in which `*` also matches `/`. A card comment whose `updated_at` differs from its `created_at` SHALL count as posted at `updated_at`.

An owner reply SHALL be a comment whose body starts with `<!-- owner-reply -->` and has a `Decision:` line of `go`, `no`, `veto` or `yes`, a `Card:` line (the card comment id; read for go, no and veto) and a `Head:` line (the full head sha; read for yes). Only comments by an approver SHALL count: the logins in the policy's `approvers` array on the base branch, else the login of the authenticated `gh` user; a reply whose `updated_at` differs from its `created_at` SHALL NOT count. A card SHALL be go'd when a counted reply `go` names its comment id and was created after the card's effective time, and no counted reply `no` or `veto` naming it was created after that go. A card SHALL be vetoed when a counted reply `no` or `veto` names it and was created after the newest go, or after the card's effective time when it has no go. A card that is not go'd SHALL also count as vetoed when a counted reply `no` or `veto` names an older card of the same PR, so a newer card never undoes an owner veto; a go on the newer card clears this.

When a card exists and is vetoed, `check` SHALL answer `REFUSED: ... vetoed by owner reply <id>`. When a card is needed and is missing or not go'd, or any changed or renamed-from path matches none of its `Files` globs, `check` SHALL answer `NEEDS-CARD <tier> <url>: <reasons>` (exit 4). When a card exists and is go'd, its `Files` globs SHALL also bound a PR of 3 files or fewer.

#### Scenario: No card on a veto PR
- **WHEN** the tier is veto and the PR has no intent card
- **THEN** the last line is `NEEDS-CARD veto <url>: ...` and the exit status is 4

#### Scenario: File outside the card
- **WHEN** the card is go'd and the PR changes a path outside its `Files`
- **THEN** the last line is `NEEDS-CARD` and names the path

#### Scenario: Edited card
- **WHEN** the card was edited after the owner's go
- **THEN** the card is not go'd and the last line is `NEEDS-CARD`

#### Scenario: Edited or non-approver reply
- **WHEN** the go reply was edited, or was posted by a login that is not an approver
- **THEN** the card is not go'd

### Requirement: Review evidence, veto timer and hold yes
The final PASS time SHALL be the `created_at` of the newest `independent-review` commit status with state `success` on the PR head sha. For tier auto, `check` SHALL accept a CI-applied `REVIEWED` label as the review unless the PR changes a workflow or local action file or is labelled `needs-human`, and otherwise SHALL require `--verdict` naming a `VERDICT: PASS` with `Review scope: full` and `Reviewed head:` equal to the head, answering `NEEDS-REVIEW <sha>` when none is given. For tier veto and hold, the CI-applied `REVIEWED` label SHALL NOT count: `check` SHALL accept a status on the head, or else a valid `--verdict`, and answer `NEEDS-REVIEW <sha>` when it has neither.

A `claude-review / review` check that failed SHALL NOT be red when the review evidence is a valid full PASS (a valid `--verdict`, or for veto and hold a status on the head) and the check run has at least one failure-level annotation, every failure-level annotation is either `Process completed with exit code 1.` or `not auto-approved, labelled needs-human: <codes>` with each code one of `t2`, `review_config`, `human_floor`, `unseen` or `size`, and at least one is the second form. Annotations that cannot be read, or hold any other message or code, SHALL leave the check red.

For tiers veto and hold, when the PASS exists only as `--verdict` and no status is on the head, `check` SHALL list `review-pass <owner/repo> <pr> <sha> <file> <reviewer-agent-id>` as a `run:` line before its wait line. A status counts only when its creator is of type `User`, so a status posted with a workflow token does not. A veto PR whose PASS time is less than 12 hours before the current time (or `LAND_NOW`, an epoch override) SHALL answer `VETO-WAIT <h>h <url>` with h the whole hours left rounded up, preceded by `veto: ready at <ISO-8601 UTC>`; with no status the clock SHALL count from now. After 12 hours it SHALL answer READY unless a card veto exists. A hold PR SHALL answer `HOLD-WAIT <url>` until a counted reply `yes` with `Head:` equal to the current head sha was created after the final PASS time; a hold PR with a valid `--verdict` and no status SHALL print the `review-pass` line and answer `HOLD-WAIT`, and one with neither SHALL answer `NEEDS-REVIEW`.

#### Scenario: Veto wait
- **WHEN** a veto PR is go'd, has a status 3 hours old and no veto
- **THEN** the output has `veto: ready at <time>` and the last line is `VETO-WAIT 9h <url>`

#### Scenario: Veto wait over
- **WHEN** the status is 12 hours old
- **THEN** the last line is `READY <sha>`

#### Scenario: Hold yes for another head
- **WHEN** the `yes` reply names an earlier head
- **THEN** the last line is `HOLD-WAIT <url>`

#### Scenario: Routing-only review failure
- **WHEN** `claude-review / review` failed with the single annotation `not auto-approved, labelled needs-human: t2` and the verdict is a full PASS on the head
- **THEN** the check is not red

#### Scenario: Real finding stays red
- **WHEN** the annotation lists `t2, important`
- **THEN** the check is `red: claude-review / review (failure)` even with a PASS

### Requirement: Head-bound reviewer verdict
`land.sh check` SHALL refuse a `--verdict` file unless its last `Reviewed head:` line equals the full head sha, its last `VERDICT` line is exactly `VERDICT: PASS` and its last `Review scope:` line is exactly `Review scope: full`. On READY for tier auto it SHALL list `review-pass <owner/repo> <pr> <sha> <file> <reviewer-agent-id>` when the repo is `nathan-iel-tran/do-no-work` and the PR is labelled `needs-human`, then `gh pr edit <pr> -R <owner/repo> --add-label REVIEWED` when the label is missing, then the pinned merge, each on its own line; for tier veto and hold it SHALL list the label command when the label is missing and the pinned merge.

#### Scenario: Verdict for an older head
- **WHEN** the verdict says `Reviewed head: <old sha>` and the head has moved
- **THEN** the last line is `REFUSED:` and says the verdict is for another head

#### Scenario: Valid verdict, label missing
- **WHEN** the verdict passes the head and `REVIEWED` is not on the PR
- **THEN** the label command and the merge command are printed on separate lines and nothing is written

## REMOVED Requirements

### Requirement: Path classes
**Reason**: Replaced by "Merge tiers": the allow, other, lockfile, test, workflow and guard classes and the owner-merge answer no longer exist.
**Migration**: Read "Merge tiers" and `land.sh classify`, which prints a tier.

### Requirement: Merge grant split in path classes
**Reason**: Replaced by "Merge tiers" and "Workflow-weakening detector": every workflow, gate-named ones included, is tier auto unless the detector or the policy bumps it.
**Migration**: A workflow edit is judged by its patch, not by the file name.

### Requirement: bin scripts under the land grant
**Reason**: Replaced by "Merge tiers": there is no allowlist; `bin/team-dispatch` and `bin/team-mechanic` are tier auto, and the remaining named `bin/` scripts are tier veto.
**Migration**: None; the named scripts stay behind an intent card and a 12-hour veto window.
