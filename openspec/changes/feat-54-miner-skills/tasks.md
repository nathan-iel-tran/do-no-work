## 1. Spec
- [ ] 1.1 Proposal, design and spec delta; `openspec validate feat-54-miner-skills --strict`

## 2. Config and lint (tests first)
- [ ] 2.1 `tests/team_miner_test.sh`: `miner.json` accepts `drafts.{enabled,auto_merge,skill_min_runs,role_min_issues,max_new_per_week}` with defaults false/false/4/4/2 and rejects bad types; then the config check in `bin/team-miner` and `examples/team/miner.json`
- [ ] 2.2 `tests/team_drafts_lint_test.sh`: `team_skill_lint` refuses a credential, each fetch-and-run form, each permission-widening string, `allowed-tools` or extra frontmatter keys, a second file, a name not equal to its directory, a public-safety hit; accepts a clean fixture; then `team_skill_lint` in `bin/team-lib.sh`

## 3. Procedure pass (tests first)
- [ ] 3.1 Tests: step trace built from a transcript fixture is fenced on stdin, redacted, and absent from prompt and argv; then the trace builder
- [ ] 3.2 Tests: a procedure citing 4 distinct runs is kept, 3 is dropped and logged, an unknown run id makes the reply invalid; minutes come from transcript timestamps; an invalid reply leaves correction filing done; then reply validation and counting
- [ ] 3.3 Tests: dedupe by `duplicate_of`, existing repo or overlay skill name, open `skill-<name>` PR and ledger; `edits_existing` files a `needs-human` draft issue and no PR; then dedupe
- [ ] 3.4 Tests: weekly cap of 2 shared with role requests, counted from the ledger across re-runs, ordered by runs then minutes; then the cap
- [ ] 3.5 Tests: PR on branch `skill-<name>` with one `SKILL.md`, docs entry and changelog fragment; body has the fleet template headings and each source run with minutes; a private run appears only as its fingerprint; a public-safety failure withholds and DMs; then filing and the draft record

## 4. Dispatcher gate (tests first)
- [ ] 4.1 `tests/team_drafts_gate_test.sh`: reviewer runs for draft records despite CI review, as `--agent reviewer` with no `--resume` and not in the drafter's worktree; then the `review_pr` change
- [ ] 4.2 Tests: merge only with PASS for the current head, required checks green, claude-review needs-human for the tier reason alone, lint clean, `auto_merge` true, dial not `less`; each missing condition waits with a reason; `REVIEWED` is applied only for draft records; then `team_draft_merge_verdict`
- [ ] 4.3 Tests: merge then `dnw-apply` then `dnw-doctor` then one DM with the PR link; then the advance step
- [ ] 4.4 Tests: BLOCK, red check and lint failure start feat-53 fix attempts with the drafter resumed twice and a fresh drafter third; exhausted goes `needs-human` and DMs; then the wiring

## 5. Role requests (tests first; after #104 and feat-50 merge)
- [ ] 5.1 Tests: a struggle with 4 distinct issues each confirmed by a record signal runs `team-mechanic build --name <name> --request <file>` once; 3, or an issue with no signal, does not; a mechanic refusal does not use the cap; then the hand-off in `bin/team-miner`
- [ ] 5.2 `tests/team_mechanic_test.sh`: `--request` fences the evidence and switches the fixed PR section to the auto-merge wording; builds without it stay owner-merge-only; then `bin/team-mechanic` and `claude/agents/mechanic.md`
- [ ] 5.3 Tests: a role PR with tools a subset of the effective engineer tools and new files only merges through the gate; a wider tool, `mcp_servers`, or a modified existing card gets `needs-human` and a DM; then the role rule

## 6. Stale, cards and status (tests first)
- [ ] 6.1 Tests: a correction class with 2 events contradicting a miner-drafted skill opens a PR adding only `disable-model-invocation: true` and `stale:`; a non-drafted skill is ignored; then the stale step
- [ ] 6.2 `tests/team_agents_test.sh`: reviewer card has the BLOCK rule for credentials, fetch-and-run and permission widening; miner card documents `procedures`, `struggles` and `contradicts`; then the cards
- [ ] 6.3 `tests/team_status_test.sh`: draft records listed with type, PR, verdict and waiting reason; then `bin/team-status`
- [ ] 6.4 `tests/dnw_apply_test.sh`: guard list includes `bin/team-miner`, `bin/team-mechanic`, `claude/agents/miner.md`, `claude/agents/reviewer.md`; then `bin/dnw-apply`

## 7. Docs and release
- [ ] 7.1 `docs/team.md`, `docs/config.md`, `docs/scripts.md`, `docs/skills.md`, `docs/REFERENCE.md`, README
- [ ] 7.2 `changelog.d/feat-54.md`; TODO, PLAN current state
- [ ] 7.3 `./tests/run-all.sh`, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, `openspec validate --all --strict`
