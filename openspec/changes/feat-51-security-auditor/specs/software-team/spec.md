## ADDED Requirements

### Requirement: Weekly security auditor
`bin/team-security [--dry-run] [<owner/repo>]` SHALL, with one argument that must pass the same scope check (otherwise exit 2 with the reason, nothing cloned) audit only that repo, print a last `summary:` line, and SHALL, for every repo `team_repo_allowed` accepts that is not archived (deny list, engine repo, private config repo and `allow_topic` apply; a failed topic search fails the run before any clone), shallow-clone the default branch into a scratch directory, record the head SHA, run each installed scanner (`gitleaks` on the tree and on history bounded by `security.history_commits`, `osv-scanner` on lockfiles, `semgrep` only with a configured local ruleset) and one headless `claude -p --agent security` pass whose tools are only Read, Grep and Glob, with the clone as working directory, `dontAsk` permissions, strict MCP configuration, no shell and no network. A scanner that is not installed SHALL be listed as `not installed` in the log, the run record and `team-status`, and SHALL NOT fail the run; an installed scanner that fails SHALL be a reported error. The model pass SHALL run on a scratch copy of the clone with no `.git`, no symlinks and every `.claude`, `CLAUDE.md`, `CLAUDE.local.md` and `.mcp.json` at any depth renamed so they are readable as data but never loaded, started without `CLAUDECODE`, with `--setting-sources ""` so no user, project or local settings merge in (the owner's user settings allow bare `Read`, which would make reads outside the copy possible), its agent passed with `--agents` from the installed `security.md`, and only the `--settings` file the script writes, which sets `disableAllHooks` and `blockReadsOutsideWorkingDirectories`, allows `Read(./**)` and denies the home directory and system paths. `osv-scanner` SHALL run with an explicit empty `--config`, so the audited repo's own `osv-scanner.toml` cannot mute a vulnerability. Every `.gitleaksignore` and `.semgrepignore` SHALL be deleted from the clone before scanning and semgrep SHALL run with `--disable-nosem` and `--no-git-ignore`, so the audited repo cannot mute a scanner. History findings of a commit listed in `.git/shallow` (whose diff is the whole tree) SHALL be dropped, so the window moving does not re-report. Findings of semgrep and the model SHALL be checked for secrets before anything is written (patterns always, gitleaks when installed; the run says when only patterns were used) and a hit SHALL replace the evidence with `evidence withheld (secret detected)`. Every finding file path SHALL be relative, without `..` or control characters, or the finding is dropped with a reported error, and every rendered field SHALL be neutralised. The clone, every scanner and the model pass SHALL each be bounded by a configured timeout (`security.scan_timeout_seconds`, `security.model_timeout_seconds`) and a timeout SHALL be a reported error. A run lock SHALL make a second concurrent run exit 3 with "already running"; a `running` record SHALL be written at the start and replaced atomically at the end, the log SHALL be appended, and a single-repo run SHALL write its record and log under `security/single/` so it never replaces the fleet record. `--detach` SHALL check the scope, start the run in the background and return at once. The prompt SHALL carry only the repo slug and head SHA. The reply SHALL be one JSON object `{"findings":[...]}` whose findings have exactly `id`, `severity` (`critical`, `high`, `medium`, `low`), `cwe`, `file` (relative, existing in the clone), `line`, `title`, `evidence`, `fix_level` (`architecture`, `types`, `lint`, `test`, `prose`) and `fix`; a malformed reply SHALL be reported as an error for that repo and the run SHALL exit 1 after finishing the other repos. Secret evidence SHALL never be quoted.

#### Scenario: Scope respected
- **WHEN** the owner lists the engine repo, the private config repo, a denied repo and an archived repo besides an allowed repo
- **THEN** only the allowed repo is cloned and scanned

#### Scenario: One repo
- **WHEN** `team-security o/app` runs and `o/app` is allowed
- **THEN** only `o/app` is cloned; for the engine repo, the private config repo, a denied, archived or out-of-topic repo it exits 2 with the reason

#### Scenario: Chief launches it
- **WHEN** the chief's Bash hook sees `team-security` or `team-security <owner/repo>`
- **THEN** it is allowed, and any other argument, pipe, redirect or expansion is denied

#### Scenario: Missing scanner
- **WHEN** `osv-scanner` is not on the PATH
- **THEN** the run still exits 0, and the log, record and `team-status` say `osv-scanner` is not installed

#### Scenario: Malformed model output
- **WHEN** the model reply is not JSON, has an extra key, an unknown severity or a file that does not exist
- **THEN** the repo is reported as an error, the run exits 1, and scanner findings of that repo are still processed

#### Scenario: Hostile repo configuration
- **WHEN** the clone holds `.claude/settings.json`, nested `CLAUDE.md` files and a symlink to a host file
- **THEN** the pass copy has none of them under their names, no `.git`, and the pass loads no settings source and refuses reads outside the copy

#### Scenario: Secret in model text
- **WHEN** the model or semgrep quotes a token as evidence
- **THEN** the evidence is replaced with `evidence withheld (secret detected)` and the token is in no issue, report, log or record

### Requirement: Public-safe security reporting
Every finding SHALL get a fingerprint of repo, rule or CWE, file, normalised title and, for gitleaks, the scanner's own per-instance fingerprint (never the secret), so two secrets of one rule in one file are two findings, deduped against the ledger in the team state directory, so a finding is reported once. A public repo, or a repo missing from the visibility listing, SHALL never receive an issue, comment or any write; its new findings SHALL be written to `<TEAM_CONFIG_DIR>/<security.report_dir>/<date>.md` when the config repo is listed private, otherwise to `$TEAM_STATE_DIR/security/withheld/<date>.md`, and the owner SHALL get one DM line with counts and the location and no title or evidence. A private repo SHALL get one issue per finding class (repo and CWE) labelled `security` and never `ready`, quoting the evidence and the fix level, with every scanner or model text neutralised so it cannot mention, reference, close or link; a class with an open `security` issue carrying its marker SHALL get one comment with the new findings instead. A finding of severity high or critical SHALL also DM the owner. The ledger entry SHALL be written right after each filing. A ledger that is unreadable, not a JSON object or without a `findings` map SHALL fail the run before any finding is reported; only an absent ledger or an absent fingerprint reads as "not seen".

#### Scenario: Public repo
- **WHEN** a public repo has a high finding
- **THEN** no `gh issue` call is made for it, the finding is in the report file, and the DM names counts only

#### Scenario: Private repo
- **WHEN** a private repo has two findings of one CWE
- **THEN** one issue is created with label `security`, no `ready` appears in any `gh` call, and the body quotes the evidence and the fix level

#### Scenario: Second run
- **WHEN** the same findings are returned again
- **THEN** no issue, comment or report entry is made for them

#### Scenario: High severity
- **WHEN** a finding is high or critical in any repo
- **THEN** a DM line is sent

### Requirement: Security status and config
`team-status` SHALL print one `security` line from the latest run record with the date, status, findings by severity, new findings, scanners missing and errors. `config.json` SHALL accept a `security` object with `report_dir`, `semgrep_rules` and `history_commits`; an unknown key or a wrong type SHALL exit 2.

#### Scenario: Strict config
- **WHEN** `security.report_dir` is `../x`
- **THEN** config loading exits 2 and names the key
