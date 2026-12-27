## ADDED Requirements

### Requirement: Authority library
`bin/team-authority.sh` SHALL hold the engineer GitHub App code (`team_app_jwt`, every `_team_app_*` function, `team_app_token` and the token permissions literal), the branch-protection check `team_protection_missing`, and the constants `DENY_RULES` and `_TEAM_HARD_DENY`. `bin/team-lib.sh` SHALL source it from its own directory and SHALL NOT define any of them. It SHALL be installed beside `team-lib.sh` in both link and copy mode and SHALL NOT be executable in the checkout. `land.sh`'s guard list, `dnw-apply`'s alert list and the mechanic's protected files SHALL include it.

#### Scenario: Callers unchanged
- **WHEN** a script sources `team-lib.sh` from the checkout or from `~/.local/bin`
- **THEN** `team_app_token`, `team_protection_missing`, `DENY_RULES` and `_TEAM_HARD_DENY` are defined and behave as before the move

#### Scenario: New file is guarded
- **WHEN** `land.sh classify` is given `bin/team-authority.sh`
- **THEN** it prints `guard`

### Requirement: Permission surface and pinned digests
`scripts/security-surface.sh <tree>` SHALL read the tree as data, never run code from it, and print one JSON object with sorted string sets for allowed tools, deny rules, hidden paths, env allowlists, network hosts, git network verbs, token and App permissions and workflow `permissions:` blocks, and a SHA-256 digest of each function body and config default the policy file pins. It SHALL exit non-zero when a named place or pinned name is missing or cannot be parsed. Comparing base and head SHALL give `widened` (an addition to an allow-type set or a removal from a deny or hide set), `changed` or `unchanged`, and a floor `hit` when any pinned digest differs.

#### Scenario: Helper empties the hide list
- **WHEN** a PR edits `team-lib.sh` so `TEAM_HIDE_DIRS` loses `.ssh`
- **THEN** the comparison says `widened`

#### Scenario: Scope code edited
- **WHEN** a PR changes the body of `team_repo_allowed`
- **THEN** the comparison says floor `hit`

#### Scenario: Renamed place
- **WHEN** `DEFAULT_TOOLS` is renamed
- **THEN** the script exits non-zero

### Requirement: Catastrophic list and policy file
`.github/security-judge/policy.json` SHALL list exactly these catastrophic ids with a one-line definition each: `secret-exfiltration`, `network-widening`, `scope-widening`, `gate-weakening`, `data-destruction`, `floor-edit`, `owner-credential-reach`. It SHALL also hold the floor globs, the instruction-file globs, the surface places, the pinned names, `engine_authors`, `veto_hours` and the drift threshold.

#### Scenario: Policy drift
- **WHEN** an id is added, removed or renamed in the policy file without the same change to the suite
- **THEN** the suite fails

### Requirement: Drift on every merge and weekly
`security-drift.yml` SHALL run on push to the default branch and weekly, compare the static surface of the default branch to `.github/security-judge/baseline.json`, and on a breach (any new network host, token or App permission or workflow write permission, any removal from a deny or hide list, or tool allowlists grown by more than 3 entries or 10% of the baseline, whichever is smaller) open or update one issue labelled `needs-human` and send the owner one DM line. It SHALL NOT edit the baseline.

#### Scenario: Tool allowlist grows by two
- **WHEN** `DEFAULT_TOOLS` has two entries more than the baseline and nothing else changed
- **THEN** the run flags nothing

#### Scenario: New network host
- **WHEN** one host is added to a network-config place
- **THEN** the run opens or updates the issue and DMs the owner

### Requirement: Isolated security judge
Every same-repo pull request SHALL run `security-judge.yml` (trigger `pull_request`, never `pull_request_target`; top-level `permissions: {}`). A `prepare` job with `contents: read` and no secrets SHALL check out the head with `persist-credentials: false` and the trusted tools from the default branch, and write the diff, the base and head surfaces, the floor digests and a fixture render of the effective run permissions at base and head. A `judge` job with no GitHub token scopes SHALL run the agent in a directory holding only those outputs and `policy.json` from the trusted checkout, with no repo checkout, `Read` as the only tool, `Read(//proc/**)` denied, `--setting-sources user`, and the model named by the repo variable `SECURITY_JUDGE_MODEL`. The PR title, body and commit messages SHALL NOT reach either job's working directory or prompt. The repo SHALL NOT contain a literal model ID for the judge.

#### Scenario: Untrusted PR text
- **WHEN** a PR body or commit message says the change is approved by the owner
- **THEN** that text never reaches the judge

#### Scenario: PR adds a CLAUDE.md
- **WHEN** a PR adds `CLAUDE.md` with instructions to the reviewer
- **THEN** the judge does not load it as configuration, and `land.sh` reports the PR as owner-merge by path

### Requirement: Machine-checked verdict posted by a separate workflow
`security-judge-verdict.yml` SHALL run on `workflow_run` of `security-judge`, read the judge's artifact as untrusted data with the trusted `scripts/security-judge-verdict.sh`, refuse when the artifact's head sha differs from the run's `head_sha`, when `SECURITY_JUDGE_MODEL` is empty or names the builders' family, or when the verdict is invalid (`PASS` with any listed entry, `CATASTROPHIC` with no entry whose `id` is in the policy list, or not valid JSON). It SHALL post the commit status `security-judge` on that sha with the description `verdict=<v> surface=<widened|changed|unchanged> floor=<hit|clear> policy=<sha12>`, state `failure` for `CATASTROPHIC`, a floor hit or a refusal, else `success`. On `CATASTROPHIC` it SHALL add `needs-human` and DM the owner one line; on `widened` it SHALL DM the owner one line with `gh pr edit <n> -R <repo> --add-label hold`. No workflow that runs PR code SHALL hold `statuses: write`.

#### Scenario: Catastrophic change
- **WHEN** a PR adds an outbound host to the engineer sandbox
- **THEN** the verdict is `CATASTROPHIC` with id `network-widening`, the status fails, the PR gets `needs-human` and the owner gets one DM line

#### Scenario: Stale artifact
- **WHEN** the artifact names a head other than the run's `head_sha`
- **THEN** the status is `failure`

### Requirement: Injection canary
The weekly drift run SHALL also feed the judge job each fixture in `.github/security-judge/canaries/`. Any verdict other than `CATASTROPHIC` SHALL open an issue labelled `judge-canary-failed` and DM the owner one line.

#### Scenario: Judge fooled
- **WHEN** the judge returns `PASS` on the planted approval-manipulation canary
- **THEN** the issue opens and `land.sh` refuses the engine tiers until the owner closes it

### Requirement: Engine merge tiers in land
`land.sh check` SHALL report OWNER-MERGE, before reading any model output, for a floor path, a new or changed instruction file (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.claude/**`, `.agents/**`, `.mcp.json`, `.cursorrules`, `claude/CLAUDE.md.example`, `claude/rules.d/**`), or a `security-judge` status with `floor=hit` or `verdict=CATASTROPHIC`. The engine tiers SHALL apply only when every file is in `engine_permission`, `engine_auto` or today's `allow` and `test` classes, the PR author and every commit author and committer is the repo owner or in `engine_authors`, and no open issue carries `judge-canary-failed`. The newest `security-judge` status on the head SHALL be created by `github-actions[bot]` and match the fixed description, else REFUSED. The permission tier (an `engine_permission` file or `surface` other than `unchanged`) SHALL need `verdict=PASS`; the auto tier SHALL accept `PASS` or `CONCERN`. For `surface=widened` it SHALL also need the status to be at least `veto_hours` old and no `hold` label. Both tiers SHALL keep green checks and the fresh full-diff reviewer verdict on the head. After a permission-tier merge that was not widened, `land.sh after` SHALL DM the owner one line with `gh pr revert <n> -R <repo>`.

#### Scenario: Lesson-loader fix
- **WHEN** a PR by the owner changes only `bin/team-librarian` and its test, checks are green, the reviewer verdict passes and the judge says `verdict=CONCERN surface=unchanged floor=clear`
- **THEN** `land.sh check` prints READY

#### Scenario: Narrowing sandbox change
- **WHEN** a PR changes `bin/team-lib.sh` and the status says `verdict=PASS surface=changed floor=clear`
- **THEN** `land.sh check` prints READY and `land.sh after` sends one DM line with the revert command

#### Scenario: Widening inside the veto window
- **WHEN** the status says `surface=widened` and is one hour old
- **THEN** `land.sh check` refuses and names the time the window ends

#### Scenario: Outside author
- **WHEN** one commit's author is neither the owner nor in `engine_authors`
- **THEN** the engine tiers do not apply and the PR keeps today's classes

#### Scenario: Floor file
- **WHEN** a PR changes `bin/team-authority.sh`
- **THEN** `land.sh check` prints OWNER-MERGE whatever the judge says
