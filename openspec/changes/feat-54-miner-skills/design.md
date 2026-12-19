## Approach
Two outputs from one weekly pass, both decided in bash: a skill the miner drafts, and a role request the miner hands to the mechanic. The model groups and drafts text; counting, timing, dedupe, the cap, the lint, filing, the merge gate and the install are bash over files and `gh` answers, testable with the fake `claude` and `gh` the suites already use.

## Where skills live
Settled: **do-no-work**, `claude/skills/<name>/SKILL.md`.
- It is the only skills directory with a git history, the claude-review workflow and an install path (`install.sh`, `install.ps1`, `dnw-apply`). Engineers load skills from `~/.claude/skills`, which `dnw-apply` fills from it.
- The private config repo holds lessons and `config.json`; nothing installs skills from it. The overlay can carry skills but is not a git repo, so there is no PR to review or merge.
- The owner's merge grant (17 Dec 2026) is for do-no-work.
- Cost: the repo is public. The drafted `SKILL.md` must pass `scripts/public-safety-check.sh`; if it does not, the draft is withheld (state file plus DM, no PR). The PR body cites a run in a private repo as `private run <12-hex fingerprint>` with its minutes; the mapping stays in `$TEAM_STATE_DIR/miner/drafts/<name>.json` and goes to the owner in the DM.

## Procedure pass
1. **Input.** For each engineer run record ended in the window (any status), bash builds a step trace from the run's transcript: one line per tool step, `s<n> | <offset minutes> | <tool>: <command or path, clipped 160>`, token-redacted like the correction candidates. Run ids are `r001`... The input also lists existing skills (repo and overlay names plus their `description`) and open draft PR names. All of it is fenced on stdin, as feat-42 does; the prompt carries none of it.
2. **Reply.** One JSON object with `procedures` and `struggles` (see Role requests). A procedure has `name` (slug), `summary`, `runs` (`[{run, from, to}]` step ranges), `duplicate_of` (an existing skill name or null), `edits_existing` (bool) and `skill` (the full `SKILL.md` text, frontmatter `name` and `description` only).
3. **Bash keeps** a procedure only when it cites at least `drafts.skill_min_runs` distinct runs that exist in the input, and computes minutes per run as the timestamp of step `to` minus step `from`. Invalid reply: the pass logs and stops; correction filing (already done, earlier in the run) is unaffected.
4. **Dedupe** before anything is drafted or counted: `duplicate_of` set, a name already under `claude/skills/` or the overlay, an open PR on branch `skill-<name>`, or a ledger entry for the name: dropped and logged. `edits_existing` true, or a name that exists: a `needs-human` draft issue in `engine_repo` with the summary and source runs, never a PR.

## Lint
Deterministic, in `bin/team-lib.sh` (`team_skill_lint`), run before the PR and again by the dispatcher gate on the PR diff:
- exactly one added file, `claude/skills/<name>/SKILL.md`, plus the bash-made docs entry and changelog fragment; frontmatter keys `name` (equal to the directory) and `description` only, so no `allowed-tools`, `disable-model-invocation` false by omission, no `hooks`;
- no credential shapes (the miner's redaction patterns plus `pass `, `.env`, `export *_TOKEN=`);
- no fetch-and-run: `curl`/`wget`/`iwr` piped or fed to a shell or interpreter, `bash <(`, `eval "$(curl`, `npx`/`uvx`/`pipx run` of an unpinned remote;
- no permission widening: `--dangerously-skip-permissions`, `bypassPermissions`, `--permission-mode`, `--allowedTools`, `settings.json`, `settings.local.json`, `autonomy-level`, `--no-verify`, `go full`;
- public-safety clean.
A lint failure on the first draft is withheld and logged (no fix attempt: nothing was filed).

## Cap
`drafts.max_new_per_week` (default 2) is one count shared by skills and role requests, counted from the drafts ledger over the trailing 7 days, so a re-run in the same week does not reset it. When more qualify, bash takes them by distinct runs (or issues), then total minutes. Items over the cap are logged and come back next week if they still qualify. Stale PRs and `needs-human` edit issues do not count.

## Draft records and the gate
A filed draft PR gets a record `$TEAM_STATE_DIR/runs/draft-<kind>-<name>.json` with `kind: draft`, `draft.type` (`skill` or `role`), the PR, the drafter's `session_id` and the same `ship` fields feat-53 uses for attempts (`attempts`, `attempt_log`). The dispatcher tick advances it one step, ranking with ship records:
1. **Review.** `review_pr` runs the reviewer for draft records even when `ci_review_exists` says CI reviews the repo. The reviewer is `--agent reviewer` in a fresh process and a dispatcher-made checkout of the head; never the drafter, never a resumed session. Its verdict is recorded with the head it judged.
2. **Gate** (`team_draft_merge_verdict`): reviewer `VERDICT: PASS` for the current head; every required check on the head green (required checks from branch protection, under `gate-self-merge.sh`'s grouping); `claude-review`'s verdict comment for this head has zero findings and its only `needs-human` reason is the path tier (do-no-work tiers `claude/skills/**` and `claude/agents/**` as T2, and its review check is red for that alone, so the gate reads the reason, not the check colour); the diff passes the lint (skills) or the role rule (roles); `drafts.auto_merge` true; autonomy dial not `less`.
3. **Merge.** The dispatcher applies `REVIEWED`, then merges with feat-53's mechanics (`--squash --match-head-commit`, one `update-branch` for `BEHIND`, a `gh` failure changes nothing). This is the one place the dispatcher applies `REVIEWED`.
4. **Install.** feat-53's `dnw-apply` deploy kind. A skill or a new role card is not on the guard list, so it installs; `dnw-doctor` is the check.
5. **DM.** `claude-notify.sh` with the PR link and the source runs.

## Fix attempts
A reviewer `VERDICT: BLOCK`, a red required check, a `claude-review` finding or a lint failure on a later head is a failure under feat-53's Fix attempts requirement, with the drafter in the engineer's place: attempts 1 and 2 resume the drafter's session (the miner's skill pass with `--resume` and `--tools ""`, returning a revised `SKILL.md` that bash lints and pushes; the mechanic's own session in its worktree), attempt 3 is a fresh drafter process given only the evidence and every reviewer report, fenced. Cap, counter, `failure.md` and the exhausted path (`needs-human`, comment, DM) are feat-53's, unchanged.

## Role requests
- **Signal.** Struggling runs are engineer records with no role or role `eng` and one of: `ship.attempts` above 0, concluded `needs-human` or `blocked`, or an issue cited by a correction class this week. They go in the same fenced input with the issue title (fenced, untrusted). `struggles` in the reply: `name`, `summary`, `issues` (run ids), `description` (one paragraph for the mechanic).
- **Bash keeps** a struggle when it cites at least `drafts.role_min_issues` distinct issues, each of which bash confirms has a struggle signal in its record. Dedupe against `claude/agents/*.md` names, open `role-<name>` branches and the ledger.
- **Hand-off.** `team-miner` runs `team-mechanic build --name <name> --request <evidence file> '<description>'`. `--request` (new in #104) passes the fenced evidence (issue keys, signals, run fingerprints) and marks the PR as a miner request. A description the mechanic refuses (exit 2, its forbidden-grant patterns) is logged and does not count against the cap. A mechanic exit 1 is logged and DMs the owner.
- **Gate.** The dispatcher makes a `draft-role-<name>` record for the PR and runs the same review and gate, with the role rule in place of the skill lint: the diff adds `claude/agents/<name>.md` and `examples/team/roles/<name>.json` as new files and modifies no existing file under `claude/agents/` or `claude/skills/`; the card's `tools` and the entry's `allowed_tools` are each a subset of the engineer's effective tools (`eng_allowed_tools`, or `DEFAULT_TOOLS` when that is empty); no `mcp_servers`; `team_roles_validate` passes. Otherwise the dispatcher adds `needs-human` and DMs; the owner merges or closes it.
- **Not routed yet.** A merged role is installed but no issue routes to it until the owner adds the entry to the private `config.json` `roles` map; the DM says so and includes the example entry.

**Dependency on #104.** #104 (feat-52) makes every mechanic PR owner-merge-only, with a fixed PR section saying so, and its spec says only the owner merges. This change replaces that rule for `build --request` PRs that meet the role rule above: the fixed section then says the PR auto-merges after the reviewer passes, unless the dispatcher marks it `needs-human`. Owner-description builds and every `repair` PR stay owner-merge-only. #104 must merge first, and this change's mechanic tasks edit its code and card.

## Stale skills
Each week the correction pass input also lists miner-drafted skills (those whose ledger entry exists). A correction class may name `contradicts` (skill names); bash checks the name is miner-drafted and the class has at least 2 distinct source events, then opens a PR that only adds `disable-model-invocation: true` and a `stale:` frontmatter line (date and the class key) to that skill. It goes through the same gate; any other diff is `needs-human`. It does not count against the cap.

## Security model
- **Who gains what.** The miner gains no tool. The mechanic gains nothing in what it can do; only who merges its eligible PRs changes. The dispatcher may apply `REVIEWED` and merge for draft records, under the gate above. The engineer gains nothing.
- **Untrusted text.** Transcripts, issue titles and tool output reach the miner only fenced on stdin. Drafted text reaches GitHub only after the lint, and the reviewer card gains an explicit BLOCK for credentials, fetch-and-run and permission widening in any `claude/skills/` or `claude/agents/` file, so a lint gap still needs the reviewer to miss it too.
- **Blast radius.** A merged skill loads into every later session on every machine. Bounds: two new items a week, new files only, one file per skill, reviewer pass, green checks, a DM per merge, `drafts.auto_merge` off by default, and `dnw-apply` guard alerts for the files that decide all this.

## Open questions
1. Should a merged role's `roles` entry be proposed automatically as a PR in the private config repo, or stay a manual step (current choice: manual, the role is inert until then)?
2. Should the librarian also mark skills stale from lessons, or only the miner from correction classes (current choice: miner only)?
3. Is a skill drafted from private-repo runs useful when it must be public-safe? If many are withheld, a private skill path (overlay plus a config-repo PR) may be worth a later change.
4. Should the gate also require a verifier pass (feat-53) once the engine repo has a verify skill, or is the reviewer enough for single-file skills?
