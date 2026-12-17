## Approach
Everything that decides scope, what is scanned, what is filed and where is bash, `gh`, `jq` and the scanners, tested with fake `gh`, `claude` and scanners. The model only reads the clone and returns findings. Like the miner: fenced, fail closed; unlike it, the agent has Read, Grep and Glob, so the clone is the untrusted surface.

## Scope and clone
`gh repo list <owner>` once per owner gives visibility and archived state. A repo is audited only if `team_repo_allowed` says so (deny list, engine repo, private config repo and `allow_topic` apply) and it is not archived. A failed topic search fails the run before anything is cloned. Each repo is cloned with `gh repo clone <repo> <dir> -- --depth <history_commits> --single-branch --quiet` into a scratch directory removed on exit; the head SHA comes from `git rev-parse HEAD`. A repo missing from the listing counts as public.

The scanners read the clone. The model pass runs on a scratch copy made with `tar --exclude=.git`: no `.git` (nothing git-aware fires), every symlink deleted, and every `.claude`, `CLAUDE.md`, `CLAUDE.local.md` and `.mcp.json` at any depth renamed (`_claude-config`, `_CLAUDE.md.txt`, ...) so they are data, not configuration. `claude` runs without `CLAUDECODE`, with `--setting-sources user` and a `--settings` file with `disableAllHooks: true`, `permissions.allow: ["Read(./**)"]` and deny rules for the home directory and system paths (user hooks such as `stop-gate` would otherwise run the repo's tests with the owner's token). The scratch directory must not be under a denied path.

Before anything is written, semgrep and model text is checked for secrets with a pattern list and, when installed, gitleaks over the text; a hit replaces the evidence. Paths are validated and every rendered field is neutralised; findings are fingerprinted from a JSON-encoded tuple. Each step is bounded by `security.scan_timeout_seconds` or `security.model_timeout_seconds`. A run lock (`security/lock`, live pid; separate from the dispatcher lock) allows one run; `--detach` starts the run in the background for the chief, whose Bash limit is short.

## Scanners
Detected with `command -v`; each result is `ok`, `not installed`, or `failed`. `not installed` is listed in the log, the record and `team-status`, and never fails the run; `failed` (installed, bad exit or unreadable output) is a reported repo error.
- `gitleaks detect --no-git --redact` on the tree and `gitleaks detect --redact --log-opts=--max-count=<history_commits>` on history. Evidence is never quoted (redacted), so a secret never reaches a report.
- `osv-scanner --recursive --format json` on lockfiles. Exit 0, 1 (vulnerabilities) and 128 (no packages) are results.
- `semgrep scan --config <security.semgrep_rules> --metrics=off --json` only when a local ruleset path is configured and exists; otherwise reported `not installed`/`not configured`. `--config auto` is never used (it fetches rules).

## Model contract
`claude -p --agent security --permission-mode dontAsk --strict-mcp-config --setting-sources user --tools "Read,Grep,Glob" --allowedTools "Read Grep Glob"` with cwd at the clone, stdin empty, the prompt carrying only the validated repo slug and head SHA. Reply: `{"findings":[...]}`; each finding has exactly `id` (`^[a-z0-9][a-z0-9-]{2,60}$`, unique), `severity` (`critical|high|medium|low`), `cwe` (`^CWE-[0-9]{1,5}$`), `file` (relative, no `..`, must exist in the clone), `line` (integer >= 0), `title` (8 to 120), `evidence` (up to 300), `fix_level` (`architecture|types|lint|test|prose`) and `fix` (up to 400); single-line, no `<!--`; at most 50. Anything else is a reported error for that repo and its model findings are not used; scanner findings of the repo still are.

## Fingerprints, ledger, dedupe
Finding fingerprint: first 12 hex of sha256 of `repo|rule|file|normalised title`, where rule is the scanner rule or the CWE and the title is lowercased with non-alphanumerics collapsed. Class fingerprint: `repo|cwe` (scanner findings map to a CWE). State under `$TEAM_STATE_DIR/security/`: `<date>.json` (record), `<date>.log`, `ledger.json` (finding fingerprint to first seen, class, issue URL or report), `withheld/`. A finding already in the ledger is never reported again. For a class with new findings: an open `security` issue carrying the class marker (`gh issue list -R <repo> --label security --state open`) gets one comment with the new findings; otherwise one new issue. The ledger entry is written right after each create, comment or report write.

## Disclosure
- Private repo: one issue per class, labels `security` (matched case-insensitively, created only when missing) and nothing else; `ready` is never passed. Every model or scanner text passes the same `neutral` filter as the miner.
- Public repo: no issue, no comment, no advisory. Findings go to `<TEAM_CONFIG_DIR>/<report_dir>/<date>.md` when the config repo is listed private, else to `$TEAM_STATE_DIR/security/withheld/<date>.md`. The owner is DMed one line with counts and the report location, never titles or evidence.
- DM through `claude-notify.sh`: one line per run when anything new is public, or severity high or critical exists anywhere (private lines name the issue URL).

## Schedule and status
`security.enabled` (default false) adds `dnw-team-security.{service,timer}` (systemd), `dev.do-no-work.team-security` (launchd) or a crontab line, weekly at `weekday` and `at`. Disabling retires installed units on the next `install`. `team-status` prints one `security` line from the latest record: date, status, findings by severity, new count, scanners missing, error count.

## Security notes
- Untrusted: every byte of the clone and every scanner message. The model has no shell, no network, no MCP; its output is validated data, never executed or put in a shell, and bodies go through `--body-file`.
- A hostile repo cannot change the labels, target repo or destination: the script decides them from the visibility listing.
