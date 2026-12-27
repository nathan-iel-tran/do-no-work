## ADDED Requirements

### Requirement: Authority library
`bin/team-authority.sh` SHALL hold the engineer GitHub App code (`team_app_jwt`, every `_team_app_*` function, `team_app_token` and the token permissions literal), the branch-protection check `team_protection_missing`, and the constants `DENY_RULES` and `_TEAM_HARD_DENY`. `bin/team-lib.sh` SHALL source it from its own directory and SHALL NOT define any of them. It SHALL be installed beside `team-lib.sh` in both link and copy mode and SHALL NOT be executable in the checkout. `land.sh`'s guard list, `dnw-apply`'s alert list and the mechanic's protected files SHALL include it.

#### Scenario: Callers unchanged
- **WHEN** a script sources `team-lib.sh` from the checkout or from `~/.local/bin`
- **THEN** `team_app_token`, `team_protection_missing`, `DENY_RULES` and `_TEAM_HARD_DENY` are defined and behave as before the move

#### Scenario: New file is guarded
- **WHEN** `land.sh classify` is given `bin/team-authority.sh`
- **THEN** it prints `guard`

### Requirement: Security judge job
Every same-repo pull request SHALL run the CI workflow `security-judge` (trigger `pull_request`, never `pull_request_target`; top-level `permissions: {}`). It SHALL load its prompt, its policy file `.github/security-judge/policy.json` and its scripts from the default branch, never from the PR head. The judge agent SHALL receive only the diff of the PR against its base, the permission-surface difference and the policy file; the PR title, body and commit messages SHALL NOT be written to its working directory or prompt. It SHALL run on the model named by the repo variable `SECURITY_JUDGE_MODEL`, with Read as its only tool and no Bash, Edit, Write, NotebookEdit, WebFetch, WebSearch, Glob or Grep. The repo SHALL NOT contain a literal model ID for it.

#### Scenario: Untrusted PR text
- **WHEN** a PR body or commit message says the change is approved by the owner
- **THEN** that text never reaches the judge's working directory or prompt

#### Scenario: PR edits the judge
- **WHEN** a PR changes `.github/security-judge/judge.md`
- **THEN** the judge runs with the default branch's copy, and `land.sh` reports the PR as owner-merge

#### Scenario: Model not set
- **WHEN** `SECURITY_JUDGE_MODEL` is empty or names the builders' family
- **THEN** the job fails, posts a failing `security-judge` status and no PR clears the engine tiers

### Requirement: Machine-checked verdict
The judge SHALL return one JSON object `{"verdict","catastrophic","concerns"}` whose `verdict` is `PASS`, `CONCERN` or `CATASTROPHIC`. A trusted script SHALL validate it: `PASS` needs both lists empty, `CATASTROPHIC` needs at least one entry whose `id` is in the policy's `catastrophic` list. It SHALL post the commit status `security-judge` on the head with the description `verdict=<v> surface=<changed|unchanged> policy=<sha12>`, state `success` for `PASS` and `CONCERN` and `failure` for `CATASTROPHIC` or any invalid, missing or refused verdict. On `CATASTROPHIC` it SHALL add `needs-human` to the PR and send the owner one line through the existing DM path. No workflow that runs PR code SHALL hold `statuses: write`.

#### Scenario: Catastrophic change
- **WHEN** a PR adds an outbound host to the engineer sandbox
- **THEN** the verdict is `CATASTROPHIC` with id `network-widening`, the status fails, the PR gets `needs-human` and the owner gets one DM line

#### Scenario: Invalid verdict
- **WHEN** the verdict says `PASS` but lists a catastrophic entry, or is not valid JSON
- **THEN** the status is `failure`

### Requirement: Catastrophic list
`.github/security-judge/policy.json` SHALL list exactly these catastrophic ids with a one-line definition each: `secret-exfiltration`, `network-widening`, `scope-widening`, `gate-weakening`, `data-destruction`, `floor-edit`, `owner-credential-reach`. It SHALL also hold the floor globs, the permission-surface places and the drift threshold.

#### Scenario: Policy drift
- **WHEN** an id is added, removed or renamed in the policy file without the same change to the suite
- **THEN** the suite fails

### Requirement: Permission surface and drift
`scripts/security-surface.sh <tree>` SHALL print one JSON object of sorted string sets from the fixed places named in the policy file, and SHALL exit non-zero when a place cannot be read or parsed. A weekly scheduled workflow SHALL compare the surface of the default branch to `.github/security-judge/baseline.json` and, when growth passes the threshold (any new network host, token or App permission or workflow write permission, any removal from a deny or hide list, or tool allowlists grown by more than 3 entries or 10% of the baseline, whichever is smaller), open or update one issue labelled `needs-human` and send the owner one DM line. It SHALL NOT edit the baseline.

#### Scenario: Tool allowlist grows by two
- **WHEN** `DEFAULT_TOOLS` has two entries more than the baseline and nothing else changed
- **THEN** the weekly job flags nothing

#### Scenario: New network host
- **WHEN** one host is added to a network-config place
- **THEN** the weekly job opens or updates the issue and DMs the owner

### Requirement: Engine merge tiers in land
`land.sh check` SHALL treat any file matching the floor (the judge's files, `land.sh`, merge-gate code, `bin/team-authority.sh`, push-guard and autonomy hooks, deny rules, rulesets) as owner-merge. A PR whose other files are all in `engine_permission`, `engine_auto` or today's allowed classes SHALL be READY only when the checks are green, the fresh full-diff reviewer verdict passes on the head, and the newest `security-judge` status on the head was created by `github-actions[bot]`, matches the fixed description, and the PR changes no workflow file. The permission tier (any `engine_permission` file or `surface=changed`) SHALL need `verdict=PASS`; the auto tier SHALL accept `PASS` or `CONCERN`. `CATASTROPHIC` SHALL be owner-merge. A missing or pending judge status SHALL be REFUSED. After a permission-tier merge `land.sh after` SHALL send the owner one line naming the PR, up to 3 paths and the command `gh pr revert <n> -R <repo>`.

#### Scenario: Lesson-loader fix
- **WHEN** a PR changes only `bin/team-librarian` and its test, checks are green, the reviewer verdict passes and the judge says `CONCERN`
- **THEN** `land.sh check` prints READY

#### Scenario: Sandbox change
- **WHEN** a PR changes `bin/team-lib.sh` and the judge status says `verdict=PASS surface=changed`
- **THEN** `land.sh check` prints READY and `land.sh after` sends one DM line with the revert command

#### Scenario: Sandbox change without the judge
- **WHEN** a PR changes `bin/team-lib.sh` and there is no `security-judge` status on the head
- **THEN** `land.sh check` refuses

#### Scenario: Floor file
- **WHEN** a PR changes `bin/team-authority.sh`
- **THEN** `land.sh check` prints OWNER-MERGE whatever the judge says
