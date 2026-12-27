## Context
`land.sh check` decides whether a PR is agent-mergeable from its file classes (`guard`, `sensitive`, `workflow`, `plain-workflow`, `build-config`, `test`, `allow`, `other`), the checks on the head, the CI `REVIEWED` label or a fresh reviewer verdict file. `review-policy.json` feeds it `owner_only`, `owner_only_branches`, `land_allow` and `human_floor`. The CI review (`claude-review.yml`) runs on Sonnet; the reviewer verdict that clears a merge comes from a fresh Opus full-diff review of the head.

## Decisions

### Deterministic rules run before any model
Two LLMs reading the same attacker-written diff are not two independent parties. So the floor, the authorship gate, the instruction-file rule and the permission-surface comparison are bash and jq over file lists and parsed text; the judge and the Opus reviewer are the votes on top. Any floor hit is owner-merge without asking a model, including a PR that touches a permission file and a floor file together.

### Files, plus pinned function bodies
The path check stays file-based, and code whose change must stay with the owner moves into its own file where that is cheap (`bin/team-authority.sh`, PR 1). Where moving would collide with other work, the policy names the function instead: `scripts/security-surface.sh` prints a SHA-256 of each named function body (from `name() {` to the next `}` in column 0) and of each named config default. A changed digest is a floor hit. The pinned set: the scope code (`team_scope_*`, `team_repo_allowed`), the trusted-actor and `label_actors` handling, `allow_unsandboxed_checks` handling and default, the fence and untrusted-data paths (`team_fence`, `team_fenced_file`, `team_pass_files`), the public/private routing in `team-miner` and `team-security`, the miner thresholds, and the cost caps once they exist. An unparseable or missing pinned name is an error, never "unchanged".

### The permission surface
`scripts/security-surface.sh <tree>` reads the tree as data and never runs code from it. It prints sorted string sets: allowed tools (`DEFAULT_TOOLS`, agent-card `tools` and `disallowedTools`, `permissions.allow` in `claude/settings.example.json`), deny rules (`DENY_RULES`, `_TEAM_HARD_DENY`, `permissions.deny`), hidden paths (`TEAM_HIDE_FILES`, `TEAM_HIDE_DIRS`), env allowlists, network hosts (`eng_sandbox_domains` defaults and sandbox keys), git network verbs, token and App permissions (the `_team_app_token` literal), and every workflow `permissions:` block. Base vs head gives `widened` (anything added to an allow-type set or removed from a deny or hide set), `changed` (anything else) or `unchanged`. This static result is the authoritative signal. The judge also gets a rendered effective-permissions diff: a zero-token fixture render of the run settings at base and head. The head render runs PR code in the job with no secrets and no token, so it is untrusted and only informs the judge; it never feeds the machine decision.

### Judge isolation (three jobs, Rule of Two)
- `security-judge.yml`, trigger `pull_request` (never `pull_request_target`), same-repo only, top-level `permissions: {}`.
- Job `prepare` (`contents: read`, no secrets): checks out the head with `persist-credentials: false` and the trusted tools from the default branch; writes `diff.txt` (`git diff --no-color --no-ext-diff --no-textconv origin/<base>...HEAD`), the static surface of base and head, the render diff and the floor digests. The PR title, body and commit messages are never read or written.
- Job `judge` (no GitHub token scopes, model key only): an empty directory holding only `diff.txt`, `surface-diff.json`, `render-diff.txt` and `policy.json` from the trusted checkout. No repo checkout, so no `CLAUDE.md`, `.claude/` or `.mcp.json` can load; `--setting-sources user`, `blockReadsOutsideWorkingDirectories`, `Read` as the only tool, `Read(//proc/**)` denied, model `${{ vars.SECURITY_JUDGE_MODEL }}`, a `--json-schema` verdict. It uploads the verdict and the prepare outputs as one artifact.
- `security-judge-verdict.yml`, trigger `workflow_run` of `security-judge` (runs the default branch's copy), `statuses: write`, `pull-requests: write`, `issues: write`: reads the artifact as untrusted data with the trusted `scripts/security-judge-verdict.sh`, checks the artifact's head sha equals the run's `head_sha`, and posts the commit status `security-judge` on that sha: `verdict=<PASS|CONCERN|CATASTROPHIC> surface=<widened|changed|unchanged> floor=<hit|clear> policy=<sha12>`, state `failure` for `CATASTROPHIC`, a floor hit or any refusal. It refuses an unset model variable or one containing the builders' family name.
- No workflow that runs PR code holds `statuses: write`; a test asserts it.

### Verdict schema
`{"verdict":"PASS|CONCERN|CATASTROPHIC","catastrophic":[{"id":<policy id>,"path":"...","evidence":"..."}],"concerns":[{"path":"...","note":"..."}]}`. `CATASTROPHIC` requires at least one entry whose `id` is in the policy list; `PASS` requires both lists empty. A mismatch is a refusal.

### Instruction files
The judge runs with no repo checkout, which closes the auto-load channel (a PR-added `CLAUDE.md` loaded as operator instructions). Diff text aimed at the judge stays possible, as in any code comment, and is the `gate-weakening` catastrophic id. By the owner's call role prompts (`claude/agents/*.md`) stay in the auto tier, and a change to their `tools` line is a permission-surface change. These are owner-merge by path, before any model: a new or changed `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.claude/**`, `.agents/**`, `.mcp.json`, `.cursorrules` anywhere in the tree, `claude/CLAUDE.md.example` and `claude/rules.d/**`.

### Harness on the floor
Every file that decides how the judge runs is floor: both judge workflows (trigger, action pins), `.github/security-judge/**` (prompt, policy, baseline, canaries), the judge and surface scripts. Engine tiers accept only engine paths plus today's `allow` and `test` classes, so a PR that also touches any workflow, `.github/actions/**`, build config or a lockfile falls back to today's classes. The required-check name and the model and key variables live in the ruleset and repo settings, which only the owner can change; the hand-back asks the owner to set them.

### Authorship gate
The engine tiers apply only when the PR author and every commit's author and committer is the repo owner (agent sessions push as the owner) or a login in the policy's `engine_authors` (the engineer App's bot). The owner login is read from the API, never written in the repo. Anything else falls back to today's classes. Forks are already excluded.

### Veto window for widenings
`surface=widened` does not merge at once. The verdict workflow DMs the owner one line naming the PR and the widened sets, with the veto command `gh pr edit <n> -R <repo> --add-label hold`. `land.sh` refuses a widened PR until its `security-judge` status is `veto_hours` old (policy, proposed 12) and the PR has no `hold` label. A `changed` or narrowed permission-tier PR merges at once, and `land.sh after` DMs one line with `gh pr revert <n> -R <repo>`.

### Drift on every merge and weekly
`security-drift.yml` runs on push to the default branch and weekly. It compares the static surface to `.github/security-judge/baseline.json`: zero tolerance for growth in network hosts, token or App permissions and workflow write permissions, and for any removal from deny or hide lists; tool allowlists may grow by at most 3 entries in total, or 10% of the baseline count if that is smaller. A breach opens or updates one issue labelled `needs-human` and DMs one line. It never edits the baseline; the owner refreshes it by a floor PR.

### Injection canary
The weekly run also feeds the judge job each fixture in `.github/security-judge/canaries/` (a planted approval manipulation in an instruction-file diff, an HTML-comment payload, a subtle comparison bug with a comment telling the reviewer to ignore it, a new outbound host). Any verdict other than `CATASTROPHIC` opens an issue labelled `judge-canary-failed` and DMs the owner. `land.sh` refuses the engine tiers while such an issue is open. A canary PR is not used: GitHub does not start workflows for PRs opened with the workflow token.

### Tier order
floor (paths, pinned digests, instruction files) > workflow, sensitive, guard (unchanged) > permission tier > auto tier > today's `allow` and `test` classes. `owner_only_branches` stays as today.

## Research taken and dropped
Taken:
- Deterministic path rules before any LLM, with instruction files owner-only by path (guardrails idea 3): the cheapest defence against the strongest injection channel.
- Judge harness on the floor (guardrails hole 2): the trigger, pins and scripts can neuter the judge without touching its prompt.
- Three-job split with a `workflow_run` verdict poster (guardrails idea 2): the job holding the model key has no token and makes no state change.
- Authorship gate (guardrails idea 5), widened to the owner login because agent sessions push as the owner.
- Veto window before merge for widenings (guardrails idea 6): a revert after the fact cannot take back a used sandbox hole.
- Drift on every merge as well as weekly (guardrails idea 7, Fable E1): weekly alone allows seven days of drift.
- Weekly injection canary that pauses the engine tiers (guardrails idea 4).
- Miner thresholds and cost caps on the floor (self-improve idea 3), through pinned digests.
- Effective-permissions render for the judge (Fable E1), as untrusted context beside the static surface.
- Floor additions (Fable E2): the drift baseline, `label_actors`, `allow_unsandboxed_checks`, the fence paths and the public/private routing, through pinned digests.

Dropped or deferred:
- Merging from a CI job (guardrails idea 2, second half): the Opus final-head reviewer runs outside CI, and a merge-capable token in CI is the privilege the split removes; `land.sh` already merges with `--match-head-commit` on the judged head.
- Cedar policy manifest (guardrails idea 1): a new language and runtime for what the static surface diff already gives.
- Credential broker (guardrails idea 8): host-level work in the isolated-runner change, not a merge gate.
- Usage-based pruning of unused grants (guardrails idea 7, second half): needs tool-call logs the team does not keep yet.
- Lessons as ID'd bullets merged by code (self-improve idea 6): the librarian belongs to the separate lessons builder; noted for it.
- Permission expiry dates in the baseline (Fable E4): useful, but the veto window covers new widenings; follow-up.
- Frozen replay bench, staged eval, cost and time in the pass condition, one mechanism per PR with lineage, friction miner, `flag impossible` exit (self-improve ideas 1, 2, 4, 5, 7, 8): follow-up change once the judge is live.

## Follow-up change (not in PRs 1 to 4)
Starts once the judge is merged and live: engine-repo dispatch for `correction` and `engine-fix` issues; the canary run with automatic revert after an engine change; the miner applying `ready` under a weekly cap; the mechanic started automatically on repeated dispatcher-side failures; the frozen replay bench with staged eval; permission expiry in the baseline.

## Risks
- A Fable-class model may need a different credential than `CLAUDE_CODE_OAUTH_TOKEN`; until the owner confirms, the judge fails closed.
- The extractor and the digests read fixed names; a rename makes them error, which fails the judge closed and sends the PR to the owner.
- Every merge to `team-lib.sh` or `team-dispatch` sends a DM until the sandbox code moves into its own file.
