# Skills and agents

Skills install to `~/.claude/skills/<name>/`. Delete a skill folder to remove it. Upstream skills listed in `skills-upstream.txt` install separately; see [`skills-upstream.txt`](config.md#skills-upstreamtxt) for those and the plugin list. [Back to the catalogue](REFERENCE.md).

---

## Skills

### `autobuild`

Hands-off feature loop for an OpenSpec repo: it scouts, builds up to three features and merges them one at a time.

| When it runs | Say "autobuild", "keep building features" or "scout and build" |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/autobuild/SKILL.md`](../claude/skills/autobuild/SKILL.md) |

<details>
<summary>Details and examples</summary>

1. Scout the repo from `PLAN.md`'s outcome and signals, with a background research agent.
2. Pick up to three features.
3. Cut worktrees from `origin/main` with pre-assigned IDs.
4. Build in parallel [`implementer`](#implementer) agents.
5. Each `implementer` reviews and waits for CI. A fresh `reviewer` then reads each PR's final head.
6. Merge once CI has applied `REVIEWED`, pinned to the reviewed head. Rebase the next PR.
7. Verify live, then log.

- In an OpenSpec repo, "autobuild, go" picks three features, opens three PRs and merges them one at a time.
- Stops without `openspec/config.yaml`.
- Builds only up to open PRs when the dial is `less`.
- Stops at once if you reject a tool call.
- Reads `REPOS.md`, `TODO.md`, `PLAN.md` and `.claude/HANDOFF.md`. The model comes from `~/.claude/rules/pstack-models.md`.
- See the [diagram](../README.md#autobuild-hands-off-feature-loop).

</details>

### `backlog`

Rebuilds `personal-kb/backlog.md`, one read-only list of open TODOs and issues across repos.

| When it runs | "what's open", "backlog", or `python3 ~/.claude/skills/backlog/generate.py` |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`SKILL.md`](../claude/skills/backlog/SKILL.md), [`generate.py`](../claude/skills/backlog/generate.py) |

<details>
<summary>Details and examples</summary>

- Collects every real repo's open `- [ ]` TODO lines plus open GitHub issues, grouped by urgency. Worktrees are skipped.
- `python3 ~/.claude/skills/backlog/generate.py --no-gh` rebuilds offline; `--no-gh` skips issue calls.
- Never hand-edit the output. Edit the repo's `TODO.md`.
- Tests: `test_generate.py`. CI runs it with `uvx pytest`.
- The merge hook that ticks TODOs is in [`hook-install.md`](../claude/skills/backlog/hook-install.md). See [`flip-todo-on-merge`](hooks.md#flip-todo-on-merge).

</details>

### `call`

Transcribes the newest call recording on your machine and summarises it.

| When it runs | "transcribe the last call", `/call`, or a path to a recording |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/call/SKILL.md`](../claude/skills/call/SKILL.md) |

<details>
<summary>Details and examples</summary>

- Runs `transcribe --last` (Parakeet on CPU) and reads the `[mm:ss]` transcript.
- Summarises key points, action items and open questions, with timestamps, then offers to file it.
- Audio never leaves the machine.
- Needs the Parakeet install `transcribe` expects (not automated) and `callrec` or OBS recordings.
- Edit the filing path (personal-kb) in the skill.

</details>

### `floor`

Cost analysis that cuts a lane until every cost has a floor reason: time, big-O, CPU, memory, disk, network, tokens and money.

| When it runs | `/floor <lane> [--runs N] [--max-fixes N] [--measure-only]`, "why is this slow", "floor ledger", "cut CI time", "resource use", "complexity of" |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/floor/SKILL.md`](../claude/skills/floor/SKILL.md) |

<details>
<summary>Details and examples</summary>

1. Picks one lane: a CI workflow, test suite, endpoint, function or agent loop.
2. Measures it over 3 or more runs; never estimates what it can measure.
3. Writes a ledger, `| Cost | Now | Floor | Floor reason | Gap |`. A row with no floor reason is a target.
4. Ranks fixes by gap times frequency over risk, at most 5 per run.
5. Hands each fix to a sonnet [`implementer`](#implementer), one PR each. The skill never edits code.
6. Reports `| What | Before | After | Change | Runs |`.

- Run it in the main session, or spawn the [`investigator`](#investigator) agent with a brief to read the skill file (the agent has no Skill tool).
- `/floor ci.yml --measure-only` stops after the ranked ledger.

</details>

### `hookify`

Turns a correction into an enforced rule: one markdown file for [`rules-gate`](hooks.md#rules-gate) plus a test case.

| When it runs | Say "/hookify" or "make that a rule" (never loads on its own) |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/hookify/SKILL.md`](../claude/skills/hookify/SKILL.md) |

<details>
<summary>Details and examples</summary>

1. Quote the real past instance.
2. Check no hook already guards it.
3. Write `claude/rules.d/<action>-<what>.md`.
4. Add a case that fails on the instance, and near misses that pass, to `tests/rules_gate_test.sh`.
5. Run the suite and update the hooks doc.

- `disable-model-invocation: true`, so it costs no always-loaded tokens.
- `prompt` and `stop` rules are not supported yet; it says so and stops.

</details>

### `land`

Lands one PR under the fleet merge rule: final head green and reviewed, label and pinned merge as separate commands, then install.

| When it runs | "land #N", "merge it", "get it in", or a hand-back with CI green and Review PASS |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`SKILL.md`](../claude/skills/land/SKILL.md), [`land.sh`](../claude/skills/land/land.sh) |

<details>
<summary>Details and examples</summary>

- `land.sh check <owner/repo> <pr> [--verdict <file>] [--reviewer <agent-id>]` only reads (`--reviewer` is required when the check prints a `review-pass` line, and it refuses without it). It refuses a red, pending or missing check, a draft, a closed PR and a merge state other than clean, behind or has-hooks, and prints `tier: auto|veto|hold (<reasons>)` after the `head:` line. The tier comes from the paths (renamed-from paths count), the head branch, the policy and a workflow-weakening detector; the PR takes its strictest tier (hold over veto over auto), and so does a single path that matches both a veto and a hold pattern (`sandbox/credentials.json`, `deploy/prod.env`, `claude/hooks/session-context.sh` are hold). There is no allowlist. Auto merges on the PASS and green checks, whatever its number of files; veto and hold both ask the owner and are answered alike (the label only says why). A recognised test file (`*_test.sh`, `*_test.py`, `*_test.go`, `test_*.py`, `*.test.<js|ts>`, `*.spec.<js|ts>`) under a `tests/`, `test/` or `__tests__/` directory is not hold for a word like `auth` or `token` in its name, unless a directory of its path adds a hold match or it is a hook, workflow, fixture, review, land, guard, gate, policy, sandbox or team test (the `land-skill` spec of the change lists them all); guard names, `owner_only` and `human_floor` still apply to it. The PR's own state, merge state and checks are judged first, so a closed or draft PR answers `REFUSED` and never `NEEDS-CARD`.
  - **hold**: credentials, secrets, tokens, keys and auth names, runner and launchd host config, the policy's `owner_only`, data-deleting schema paths (`migrations/`, `alembic/versions/`, `db/migrate/`, `*.sql`), any `!` policy entry, a file name with a control character, a file list that is empty, at the 3000-file cap or shorter than the PR's changed-file count, and a workflow or local action whose parsed tree changes `permissions`, `secrets` or a token or secrets string (see the detector below).
  - **veto**: guard hooks and deny rules (every `claude/hooks/` file except `team-chief-context.sh`, `team-context-budget.sh` and `compact-reinject.sh`, a top-level `hooks/` or `home/`, `claude/rules.d/`, settings files), push-guard and autonomy gates, `skills/land/` except its `evals/`, `review-pass`, `bin/review-*`, review-policy files, names with `-gate`, `_gate`, `-guard`, `_guard`, `sandbox`, `allowlist`, `allow-list`, `allow_list`, `egress` or `firewall`, `pf.conf`, rulesets, `settings.yml` and CODEOWNERS under `.github/`, `bin/team-lib.sh`, `bin/repo-bootstrap`, `bin/dnw-apply`, `bin/callrec`, `bin/team-security`, the installers (`install.sh`, `install.ps1`, `overlay-lib.sh`, `install-manifest.sh`), `pr-size` names, the policy's `human_floor`, and a `mechanic-fix-*`, `role-*` or `owner_only_branches` head branch. A path that is also hold is hold.
  - **auto**: everything else, including app code, tests, docs, build config, `bin/team-*` scripts not named above, commands, agent cards, skills, and every workflow and local action (`.github/workflows/`, `.github/actions/`, any `action.yml`), gate-named ones included.
  - **Workflow-weakening detector**: for each changed `.github/workflows/*.yml|yaml` and `action.yml` land fetches the file at the merge base (`compare` API) and at the head, parses both with `python3` and PyYAML (`claude/skills/land/workflow_diff.py`: escapes, anchors, aliases, merge and explicit keys resolved, `on` kept as a string, duplicate keys refused) and compares the trees, never diff lines. A change under `on`, `if`, `needs`, `environment`, `uses`, `runs-on`, `continue-on-error`, `paths*`, `branches*`, `types`, `tools-ref`, `strategy` or `env` (`ref` and `script` in a review workflow), a job added, removed or renamed, a mention of `reviewed`, `needs-human`, `review-pass`, `independent-review` or `claude-review`, or a rename makes the PR veto. A change under `permissions`, `secrets` or a reusable workflow's `inputs`, a string with `github.token`, `GITHUB_TOKEN`, `secrets`, `extraheader`, `.git/config`, or `${{` beside the word `github`, a changed `with:` of a gate or local action, a veto key that reads a `matrix.` or `env.` value that changed, an `issue_comment`, `workflow_run` or `pull_request_target` trigger, a `uses:` naming a gate, review, merge or guard action or a local `./` action, an expression, `matrix.` or `env.` in a gate key, a file added or removed, or a rename from a non-workflow path makes it hold. A missing `python3` or PyYAML (`dnw-doctor` warns; `pip3 install pyyaml`), a parse, fetch or compare failure, a `<<` merge key, a non-core YAML tag, a file that is not a mapping and a file name with a control character are hold; scalars follow the YAML 1.2 core schema. `run:` and `with:` edits are auto. A non-YAML file under `.github/actions/` goes through the veto and guard names, so `.github/actions/review-gate/check.sh` is veto. Only a `.yml` or `.yaml` file directly under `.github/workflows/` and an `action.yml` or `action.yaml` under `.github/actions/` skip the built-in hold names, so `.github/actions/x/kubeconfig.yaml` is hold; `prod.env`, `deploy.pem` or `scripts/token-refresh.sh` there are hold. It is deliberately conservative: a false positive costs an owner yes.
  - **Intent card**: a PR needs one when its tier is veto or hold; an auto PR never does. It is a PR comment starting `<!-- intent-card -->` with `What:`, `Why:`, `Risk:`, `Files:` (comma separated globs, `*` also matches `/`) and `Tier:` lines; the newest one counts when its author is the PR author, the `gh api user` login or an approver (a card from anyone else is ignored), and editing it voids an earlier go but never an earlier `no` or `veto`. An approver's comment `<!-- owner-reply -->` with `Decision: go` and `Card: <comment id>` makes it go'd; `no` or `veto` after the go makes `check` print `REFUSED: vetoed by owner reply <id>` (a newer card does not undo it unless it gets its own go). Approvers are the policy's `approvers` array (read from the base branch) and nothing else: agents and ori-bot post as the owner's own login, so there is no default and land refuses a policy that lists the `gh api user` login. With no approvers a card cannot be verified and `check` prints `NEEDS-OWNER <tier> <url>: ...` (exit 4); see [config](config.md) for the app-bot login to list. An edited reply never counts. A missing, un-go'd or exceeded card (any changed or renamed-from path outside its `Files`) prints `NEEDS-CARD <tier> <url>: <reasons>` (exit 4).
  - **Owner yes**: veto and hold take their review evidence from an `independent-review` success status on the head (posted by `review-pass`; a status whose creator is not a user is ignored) or a full `--verdict` PASS; the CI `REVIEWED` label never counts for them. Both answer `HOLD-WAIT <url>` (exit 6) until an approver's `Decision: yes` with `Head:` equal to the current head sha, created after the status, then `READY`. There is no timer: nothing merges because time passed. A `gh` error reading the statuses fails the run (exit 2); it never reads as "no status yet".
- **Review chain** (`--verdict` repeated, or one chain file whose first line is `Review chain:` and then one path per line; `land.sh chain <owner/repo> <pr> <sha> <verdict>...` runs the same check): one `Review scope: full` PASS, then up to 4 `Review scope: delta since <sha>` PASS links on Opus (a `Reviewer model:` line naming `opus`), each `<sha>` the previous link's `Reviewed head:`, the last on the PR head, every head an ancestor of it per the compare API. Refused: a gap or wrong base, a BLOCK after the first link or a saved BLOCK of the PR that is newer than the first link (a BLOCK restarts the chain from a new full review), a delta touching a veto, hold or workflow path or 300 or more files, a non-Opus delta, more than 5 links. [`review-pass`](scripts.md#review-pass) applies the same rules.
- **Carried PASS** (one `Review scope: full` `VERDICT: PASS` verdict for head A; the PR head H is not A): accepted only when H is reachable from A by merge commits alone, each with two parents, the first on the chain back to A and the second an ancestor of the base branch tip GitHub reports now (at most 5 merges). `land.sh` fetches the PR head and the base branch from GitHub into an empty scratch repository, with user and system git config, replace refs and the caller's environment removed, cross-checks the fetched tips against the API, redoes each merge with `git merge-tree --write-tree` and requires no conflict and the commit's own tree. Refused: a plain commit, rebase, octopus, merge of another branch, missing object, a failed fetch, a `merge` attribute in any `.gitattributes` of the parents or the merge, git older than 2.38, a PR of tier veto or hold or one that changes a workflow or local action (tiered on the PR's diff at H), and a saved BLOCK of the PR that is not before A. The output says `review: verdict PASS was for <A>, carried over clean merges of the base branch to <H>`; [`review-pass`](scripts.md#review-pass) applies the same check through `land.sh chain`. CI must still be green on H and no reviewer reads the combination of the PR and main's new code. `LAND_GIT_URL` replaces the fetch URL for tests only.
- `land.sh classify <policy-file> <path>...` prints `<tier> <path>` for each path without calling `gh` and without the detector.
- `REVIEWED` counts as CI-applied only when its newest label or unlabel event is a label by `github-actions[bot]`, the PR is tier auto, is not `needs-human` and changes no workflow or local action file. Otherwise the skill spawns a fresh `reviewer` on the head and passes its report as `--verdict`; the file's `Review scope:` line must be exactly `Review scope: full`, its `Reviewed head:` line must equal the head sha and its last verdict must be `VERDICT: PASS`. The first and the final full-diff reviews run on the card's model (Opus); a round after a BLOCK is a delta re-review spawned with `model: sonnet`; its PASS clears that round only, and a delta verdict (`Review scope: delta since <sha>`) alone or one with no scope line is refused, so the merge verdict is a fresh full-diff review of the final head or a review chain (below).
- On `READY` it prints the commands to run, one call each: `review-pass` (do-no-work `needs-human`), the `REVIEWED` label when missing, `gh pr merge --match-head-commit <sha>` (`--squash` only without a merge queue), then `land.sh after`. The session runs them so [`gate-self-merge`](hooks.md#gate-self-merge) still sees the label and the merge.
- `land.sh after <owner/repo> <pr>` runs [`pr-wait-merged`](scripts.md#pr-wait-merged), prints `MERGED <sha>`, `NOT-MERGED` (closed or dequeued) or `WAIT-FAILED` (timeout or error, rerun), and for do-no-work runs `dnw-apply` and prints its last line.
- A `claude-review / review` check that failed only with routing annotations (`not auto-approved, labelled needs-human: <codes>` with codes from `t2`, `review_config`, `human_floor`, `unseen`, `size`, plus `Process completed with exit code 1.`) is not red when the review evidence is a full PASS on the head; any other annotation keeps it red. The merge state `UNSTABLE` that this one check causes is accepted too, but only when it is the sole non-green check; any other failing or pending check, or `UNSTABLE` with every check green, still refuses.
- Review round ledger: every `check` counts the `VERDICT: BLOCK` files named `<repo>-<pr>-<sha7>.md` in `~/.claude/verdicts` that belong to the same change, whatever PR they were written for. Another PR is the same change when its title id (`[feat-12]`, `[TICKET-1]`), its branch name or its branch id prefix matches, or when it was created up to 14 days earlier and shares over half the files of the smaller PR, so renaming the change id does not reset the count. At 3 BLOCKs it answers `REFUSED: review cap reached (3 BLOCKs: <files>); owner go needed` (exit 1). Owner only: `LAND_CAP_OVERRIDE=<change-id>` (the title id or branch id prefix) in the environment of the check; no file can set it. With 1 or more earlier BLOCKs a `--verdict` file needs one distinct `Prior: <id> fixed|open|disputed` line per earlier BLOCK verdict (the [`reviewer`](#reviewer) emits them in a re-review). A verdict file of the same change whose last `VERDICT:` line is neither PASS nor BLOCK (or is missing) fails closed: `REFUSED: cannot parse the verdict in <file>`; a non-PASS file named `<repo>-<digits>...` but not `<repo>-<pr>-<sha7>.md` is refused too. The cap also applies to a CI-applied `REVIEWED` with no `--verdict`, and to a veto or hold PR whose evidence is the `independent-review` status.
- Tests: `tests/land_test.sh`, `tests/land_tiers_test.sh` and `tests/land_detector_test.sh` (fake `gh`), `tests/land_cap_test.sh` (the ledger).

</details>

### `research`

Researches a port, rewrite, migration or new feature in any project and ends in an OpenSpec change that is ready to build test-first.

| When it runs | "convert X to Y", "migrate off Z", "research this properly", "spec this out before we build" |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`SKILL.md`](../claude/skills/research/SKILL.md), [`miner.md`](../claude/skills/research/miner.md) |

<details>
<summary>Details and examples</summary>

1. Intake gate: source (or none for a new feature), target, what proves it works, out of scope. Asks if any is unclear.
2. Inventory the source into capabilities; machine-readable sources are read with `jq`/`yq`.
3. For a port, parallel read-only miners write `Requirement` (WHEN/THEN) and `Invariant` blocks with where each is enforced; unclear paths become uncertainties, never guesses.
4. Real runs back each mined scenario; scenarios without one are marked `unverified`.
5. Target conventions with `file:line` examples, then parallel web research with sources, dates and confidence, and an adopt/extend/build call per piece.
6. Writes `proposal.md`, `research.md`, `design.md`, spec deltas and test-first `tasks.md`, and validates with `--strict`. Stops before code.

- With no source, mining and real runs are skipped; scenarios come from your acceptance criteria and the research, each marked with where it came from.
- For a port, `design.md` gets a source-to-target concept map with a cited source and a gotcha per row.
- Adapted from ECC's `spec-miner`, `prp-plan`, `deep-research` and `search-first` (MIT).
- Build the result with [`autobuild`](#autobuild) or a normal worktree session.

</details>

### `tighten`

Cleanup that fixes what it reviews, for a PR or a single file.

| When it runs | `/tighten [PR# \| path] [--again] [--dry] [--tier N]`; model invocation is disabled |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/tighten/SKILL.md`](../claude/skills/tighten/SKILL.md) |

<details>
<summary>Details and examples</summary>

**PR mode**

1. Checks the PR out into a detached worktree.
2. Sizes the diff into a tier.
3. Runs one reviewer against `rubric.md`.
4. Applies bounded fixes: net-negative lines or correctness.
5. Verifies with lint and tests, then pushes.
6. Strips `REVIEWED`, adds a `tightened` label and posts one comment.

**File mode** tightens one prose or code file without losing facts.

- `/tighten 42 --dry` reports what it would change without editing.
- Refuses merged or closed PRs, forks, PRs not based on the default branch and unpushed commits.
- Wiring into the PR hook is manual: see [`HOOK-INSTALL.md`](../claude/skills/tighten/HOOK-INSTALL.md).
- Tests under `claude/skills/tighten/tests/` run in CI on Linux.

</details>

### `wanderlog`

CLI (`wl.py`) for Wanderlog's internal JSON API.

| When it runs | "my Wanderlog", or `python3 ~/.claude/skills/wanderlog/wl.py <cmd>` |
|---|---|
| **Disable** | Delete the skill folder |
| **Source** | [`claude/skills/wanderlog/SKILL.md`](../claude/skills/wanderlog/SKILL.md) |

<details>
<summary>Details and examples</summary>

- Lists trips, exports a trip to markdown, archives all trips, creates trips, adds places and notes, or makes a raw call.
- Commands: `trips`, `export`, `places`, `archive`, `trip-create`, `place-add` (biased to the trip location, or `--near <place>`), `place-remove`, `note-add`, `refresh`, `raw`.
- Typical use: `wl.py trips`, then `wl.py export <key>`.
- Auth is a `connect.sid` cookie cached at `~/.config/wanderlog/session`, refreshed with credentials from `pass personal/wanderlog`.
- `archive` writes under `~/Github/personal-kb/travel/wanderlog` by default; `--out` overrides.
- Tests: `test_wl.py`.

</details>

---

## Agents

### `reviewer`

Read-only review subagent that ends every report with `Review scope: full` or `Review scope: delta since <sha>`, `Reviewed head: <sha>` and `VERDICT: PASS` or `VERDICT: BLOCK`.

| When it runs | The parent delegates to it after a change, passing the diff or paths |
|---|---|
| **Disable** | Delete `~/.claude/agents/reviewer.md` |
| **Source** | [`claude/agents/reviewer.md`](../claude/agents/reviewer.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Grep, Glob. Model: opus. It cannot run commands or edit.
- Starts without `CLAUDE.md`, so it reads the repo's own, and any matching `openspec/changes/<id>/`.
- Reports real bugs, security issues, missing tests and clear rule violations, each with `file:line` and a failing scenario, tagged high, medium or low. It ends `VERDICT: BLOCK` only on a high or medium finding; low findings go under `Notes` and a Notes-only review passes.
- "Use the reviewer agent on `git diff origin/main`" returns findings and a verdict line.
- A full review works through the card's `## Checklist` (new branch has a failing-without-it test, spec deltas name what they replace, docs and fragment match the code, edge inputs, same bug class at every call site, no swallowed errors, no narration comments), reports every finding in one pass, nits included (nits are low and go under `Notes`; the verdict still follows the high/medium bar), and ends `Nothing else found.` before the three closing lines.
- Its `## Re-review` section applies when the prompt names the last reviewed head, lists earlier findings, gives a prior verdict file or has a `Prior findings` field (`none` included): the scope is locked to whether each earlier finding is fixed and whether the fix introduced a regression, a break the delta causes elsewhere counts as delta, and a new finding outside the delta blocks only if high or an unmet acceptance or spec requirement, lower ones go under `Notes` without changing the verdict, while new code in the delta since the last reviewed head that adds an error path or new behaviour with no test covering it blocks. The final-head full-diff review always carries `Prior findings` (every finding of every earlier round, or `none`), keeps the same lock, reads the whole diff and ends `Review scope: full`; only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field is a first review.
- Its `## Sticky grades` section: every later review gets all earlier findings and Notes and the PR's declared Open list. A finding keeps its grade while the code under it is unchanged (no re-raising a low item, no move to a higher grade), the Open list never excuses new code with no test, a late finding on code an earlier full review read says why it was missed and is at most medium unless it is a real defect, and a BLOCK report holds findings only. A found finding class is Grepped across the whole repo, docs and diagrams included.
- Edit `tools` or `model` in the front matter.

</details>

### `implementer`

Implements one task in its own worktree, has an independent reviewer pass the diff before the first push, waits for CI and hands back once.

| When it runs | The parent or `autobuild` delegates one task: "use the implementer agent on `openspec/changes/fix-12`" |
|---|---|
| **Disable** | Delete `~/.claude/agents/implementer.md` |
| **Source** | [`claude/agents/implementer.md`](../claude/agents/implementer.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Edit, Write, Glob, Grep, Bash, Agent(reviewer). Model: sonnet. Agent is how it spawns its reviewer in the foreground, and `Agent(reviewer)` limits it to that type when it runs as the main session (a spawned subagent cannot nest anyway); it fences the diff file it hands over with `team_fenced_file` and names the token in the prompt, because the reviewer reads the diff as untrusted data; there is no SendMessage because a reply reaches a nested agent only while it keeps making tool calls, and one that arrives after it ends its turn lands in the main session (seen in the feat-65 trials).
- Takes an OpenSpec change id or a brief. Works in a worktree (git with `-C`, because the shell directory resets between calls), writes the test first, then runs the repo's targeted tests, full suite and lint.
- After its last commit and before the review it runs `dnw-verify --check`, and `dnw-verify --feature` when the repo has a verify skill and the diff changes what the app does, as [`eng`](#eng) does. The receipt summary goes under Proof; no skill or a docs, tests or CI diff is one Proof line and does not block. The receipt names its commit, so only a later fix that changes the app is verified again. It goes after the `pr-proof` block's closing `</details>` so [`pr-push`](scripts.md#pr-push) keeps it. A failure it cannot fix, or that also happens on the base, is reported under Proof and Open, never looped.
- Before its first push it spawns one [`reviewer`](#reviewer) on the diff, written to a file outside the worktree, and fixes until `VERDICT: PASS`. Each later round is a fresh reviewer spawned with `model: sonnet` (the first and the final-head reviews take no `model`, so they run on the card's Opus), given the earlier findings word for word and the delta file: a re-review covers only the diff since the last reviewed head and ends `Review scope: delta since <sha>`, and a finding outside it counts only if high or an unmet acceptance or spec requirement, the rest going under `Open` (new code in the delta with an error path or behaviour and no test blocks). Before round 1 it runs the reviewer card's `## Checklist` on its own diff and fixes every instance of a finding class. A delta PASS clears that round only; `land` and `review-pass` accept only a `Review scope: full` verdict. The implementer never resumes a reviewer.
- After the push it waits for CI in the foreground (`ci-wait`), fixes red, and reviews each fix before pushing it. Its PR body ends with a `## Lessons` section of one or two bullets, or `- none`, which the librarian collects.
- Hands back once, with seven lines: `PR`, `Head`, `CI`, `Review`, `Tests`, `Open`, `Prior findings`. The last is the absolute path of one file in its `mktemp -d` directory holding every finding of every round verbatim, or `none`; the parent passes its content as `Prior findings` to the final-head reviewer, always with `Last reviewed head` (the SHA on the `Review` line) next to it, `none` or not. It reports early only when blocked on the owner, when a hard rule would break, after three failed rounds on one check, or at the review cap; `needs review` below is a hand-back before any push, not a report.
- Review cap: three `VERDICT: BLOCK` verdicts per change (enforced by `land.sh check`), whatever the findings, before and after the push together. At the third it starts no fourth round, does not push that head and hands back with `Blocked: review cap` and each open finding; the same class of finding twice is reported as a wrong approach. A delta after a PASS that changes only files under `changelog.d/` takes no new round and is named under `Open`; agent cards, skills and specs are behaviour and are never exempt.
- Every push after the first goes through [`pr-push`](scripts.md#pr-push), which reruns `pr-proof` on the local head and rewrites the body's Proof block before pushing, because CI's review reads the body as it stands when the push event fires.
- Before the first review it lists only the branches it declares untested as `| Branch | File:line | Open: <why> |` rows (or the line `none`), under `## Proof` and in the reviewer prompt, and keeps them in `Open`; from round 2 it fixes only the findings. It saves each reviewer report byte-for-byte, and the `Prior findings` file holds findings, Notes and the declared Open list.
- Never labels or merges. The parent still runs a fresh final-head review, `review-pass` and the merge.
- With no Agent tool it does not push: it hands back `needs review` with its diff file, and the parent, which spawned the reviewer and so receives its replies, runs it and resumes that same reviewer for later rounds, sending the last reviewed head, the delta file and each earlier finding with its status. The reviewer you resume keeps the model it started on (Opus), so those rounds are not on Sonnet.
- For one GitHub issue on an unattended run use [`eng`](#eng).

</details>

### `investigator`

Measures a lane or a question, ranks what to fix, hands each fix to an `implementer` in the foreground and hands back once with the findings and the PRs.

| When it runs | The parent delegates a lane: "use the investigator agent on CI time in this repo" |
|---|---|
| **Disable** | Delete `~/.claude/agents/investigator.md` |
| **Source** | [`claude/agents/investigator.md`](../claude/agents/investigator.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Glob, Grep, Bash, Write, Agent(implementer, reviewer). Model: opus. No Edit and no SendMessage; Write is for files in a scratch directory.
- Read-only on every checkout. Every finding carries a number and how it was measured, and findings are ranked by saving.
- Spawns each [`implementer`](#implementer) with `run_in_background: false`, every builder of a batch in one message (the parent's cap, else 3). A sub-agent is made to hand back when its turn ends, so a background builder would outlive it and report to the main session; it never waits with `sleep`, a reminder, Monitor or an output file.
- Each builder gets its own worktree from a fetched `origin/main`, its own branch and ID, and files disjoint from the other builders and from open PRs.
- Runs a [`reviewer`](#reviewer) on a builder's `needs review` diff, never fixes a builder's PR, and re-reviews a follow-up builder's new head up to 3 review rounds per PR (a PASS at the cap still goes to a builder to push) and lists any unpushed or unreviewed head in the PRs table.
- Hands back once as three tables: findings, PRs, owner decisions. Never labels or merges.

</details>

### `ui-designer`

Designs and builds UI in a normal session: sizes the job as a tweak, feature or direction, follows the repo's design files and `DESIGN.md` `## Decisions`, checks the page at 390x844 then 1440x900 and returns before and after screenshots. The flow is in [Design workflow](#design-workflow).

| When it runs | You or the parent ask for UI work: "use the ui-designer agent on the settings page" |
|---|---|
| **Disable** | Delete `~/.claude/agents/ui-designer.md` |
| **Source** | [`claude/agents/ui-designer.md`](../claude/agents/ui-designer.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Edit, Write, Glob, Grep, Bash, Skill and the `chrome-devtools` MCP server. Model: sonnet.
- Not the headless [`designer`](#designer): that one runs under [`team-dispatch`](scripts.md#team-dispatch) with a fenced issue and a result file. Rules 1 to 4 and the two verify bullets of rule 5 of the design rules (the second up to "Do not loop further") are word for word the same in both; `tests/design_agents_test.sh` fails when one is edited alone.
- Its first line names the size. For a direction (no approved reference, a new look, layout model or navigation, or a rejected look) it edits nothing and returns 2 or 3 standalone mockups and one `options.png`, then waits for the owner's pick. The pick is copied to `design/refs/` and logged in `## Decisions` with each rejected option.
- After a direction build it saves `build-vs-ref.png` (build beside the reference at 390x844 and 1440x900) and ends its report with "needs owner look". The main session holds the merge until the owner says yes. A feature or tweak asks the owner nothing.
- It adds a dated `## Decisions` line only from what the owner said or picked, and only when it would bind the next job, except the owner's no at a direction look, which always gets its line. One fix batch, one confirm round.
- Loads skills by size: `impeccable` alone for a tweak, plus the `no-ai-design-slop` gates for a feature or direction, motion skills only when motion changes. It may open one skill from the MengTo library for a specific technique and works without them, saying so. Setup: [the designer host setup](team.md#the-designer-host-setup).
- Browser: the MCP tools, else an installed headless browser from a script, else it says the UI was not verified.

</details>

### `design-reviewer`

Reviews a running page with fresh eyes for layout, readability, accessibility and confusing steps, and ends with `VERDICT: PASS` or `VERDICT: BLOCK`. It reviews feature and direction jobs; see [Design workflow](#design-workflow).

| When it runs | You or the parent ask for a look at a page: "use the design-reviewer agent on http://localhost:3000" |
|---|---|
| **Disable** | Delete `~/.claude/agents/design-reviewer.md` |
| **Source** | [`claude/agents/design-reviewer.md`](../claude/agents/design-reviewer.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Glob, Grep, Bash, Skill and the `chrome-devtools` MCP server. Model: sonnet. It has no Edit or Write, but it needs Bash to start the page and take screenshots, and Bash can write files. "Never edits the project" is therefore an instruction, not an enforced limit.
- Walks real tasks at 390x844 and 1440x900, in each theme, by keyboard, and in the empty, busy, error and stale states, and plays changed motion. Pass it the size, the changed views, the URL or start command and the approved reference. It reviews what changed and one task that crosses it, and opens the reference beside the build.
- At most 7 defects, worst first, each with an ID, where, what goes wrong for the person, evidence and the smallest fix. Taste is listed apart. It refines an approved direction and does not redesign.
- BLOCK needs a high or medium defect, or a page no browser could open. A broken line in `DESIGN.md` `## Decisions` and a behaviour or structure the approved reference has and the build lacks are medium defects. A preference no project file states is taste and never blocks.
- Re-review checks only the listed findings and what the fix touched, raises a new finding only if it is high, withdraws a finding the designer disputes with a `DESIGN.md` line or the reference (a dispute that cites no file withdraws nothing), gives one status line per earlier ID, and marks what remains "defect" or "owner decision". There is no third round.
- On anything but local or fixture data it stops before a step that would submit, send, pay for or delete something.
- Loads skills by size: `audit-ai-design-slop` as a removal checklist for a feature, plus the read-only `impeccable` critique for a direction, `review-animations` when motion changed. It works without them. Setup: [the designer host setup](team.md#the-designer-host-setup).

</details>

### Design workflow

How [`ui-designer`](#ui-designer) and [`design-reviewer`](#design-reviewer) split one UI job. The designer's first line names the size; the parent can override it. A **tweak** uses existing components and tokens in one view. A **feature** adds a component, view, state or motion inside the approved direction. A **direction** is a surface with no approved reference, a new look, layout model or navigation, or a look the owner rejected.

| Stage | Who | Hands on | Tweak | Feature | Direction |
|---|---|---|---|---|---|
| 1. Size and read taste (`DESIGN.md` `## Decisions` first, then `design/refs/`) | `ui-designer` | size, rules that apply | yes | yes | yes |
| 2. Options: 2-3 standalone HTML mockups on real content, one `options.png` side by side at 390 and 1440 | `ui-designer` | image and mockup paths | no | no | yes |
| 3. **Owner picks** from the image | owner | pick, in a few words | no | no | yes |
| 4. Record: picked mockup to `design/refs/`, pick and rejects to `## Decisions` | `ui-designer` | reference | no | no | yes |
| 5. Build in a worktree, one fix batch, one confirm round | `ui-designer` | before and after screenshots, differences from the reference, taste recorded | yes | yes | yes |
| 6. Design review of the running page, in parallel with code review, same head | `design-reviewer` | findings with IDs, verdict | no | yes | yes |
| 7. Fix or dispute each finding, then one re-review | both | final verdict | no | if BLOCK | if BLOCK |
| 8. **Owner looks** at `build-vs-ref.png`, the build beside the reference at 390x844 and 1440x900: yes, or a correction | owner | one image | no | no | yes |
| 9. PR, CI, independent code review, `REVIEWED`, merge: unchanged | main session | merged PR | yes | yes | yes |
| 10. Ship note shows the after image at 390 and 1440 | main session | picture, no question | yes | yes | yes |

- Round 1: the reviewer gets the size, the changed views, the reference and how to start the page, and reviews what changed plus one task that crosses it. On BLOCK the same designer gets the findings word for word and fixes each or disputes one by citing a `DESIGN.md` line or the reference, in one fix batch.
- Round 2: the same reviewer re-checks only those findings and what the fix touched, and may add a new finding only if it is high. Two rounds at most: still BLOCK means stop, with the PR held. A dispute goes to the owner as two screenshots and one question, and the answer becomes a `## Decisions` line.
- Blocks: a person stopped, misled or excluded (high); a person slowed or a WCAG AA failure (medium); an approved behaviour or structure missing against the reference (medium); a page not reviewed. A broken line in `## Decisions` is a medium defect and blocks. Unwritten taste never blocks: the rest are suggestions, at most 3 taste notes, and the designer may ignore them.
- Who wins: written project rule, then approved reference, then the reviewer on anything measured, then the designer.
- The owner is asked on a direction only, for the pick and the one look; the one other question is a dispute neither file settles. The main session holds the merge until the owner says yes; a no becomes a correction plus a `## Decisions` line. Features and tweaks merge on REVIEWED + green without asking.

### `general-purpose`

Replaces the built-in `general-purpose` subagent with one that starts with a small context: the tool allowlist leaves out MCP tools, skills and nested agents.

| When it runs | Any spawn of `general-purpose`, or a spawn with no agent type that the harness routes to it |
|---|---|
| **Disable** | Delete `~/.claude/agents/general-purpose.md` to get the built-in back |
| **Source** | [`claude/agents/general-purpose.md`](../claude/agents/general-purpose.md) |

<details>
<summary>Details and examples</summary>

- A user or project subagent with a built-in's name replaces the built-in. Tools: Read, Edit, Write, Glob, Grep, Bash, WebFetch, WebSearch. No `Agent`, `Skill` or `mcp__` tool; it is an allowlist, not a `disallowedTools` deny rule.
- `model: inherit`, so a spawn with no `model` runs on the parent's model as the built-in does, and the Agent tool's `model` still overrides.
- Why: over the 7 days to 27 Dec 2026 the built-in cost $697.36 over 214 runs with a mean first-turn context of 50.8K to 68.4K tokens, against 27.2K for `implementer`. In two headless runs on Claude Code 2.1.336 at project scope, the first turn wrote 5,741 cache tokens with this card and 23,286 with the built-in.
- Check after install: `claude agents` lists `general-purpose` as a user agent.

</details>

### `Explore`

Replaces the built-in `Explore` subagent with a read-only search agent that runs on Haiku.

| When it runs | Any spawn of `Explore`: broad fan-out searches where only the conclusion is wanted |
|---|---|
| **Disable** | Delete `~/.claude/agents/Explore.md` to get the built-in back |
| **Source** | [`claude/agents/Explore.md`](../claude/agents/Explore.md) |

<details>
<summary>Details and examples</summary>

- A user or project subagent with a built-in's name replaces the built-in. Tools: Read, Glob, Grep, Bash, WebFetch, WebSearch; no Edit or Write. Model: haiku.
- `omitClaudeMd: true` (the built-in already starts without `CLAUDE.md`) and `autoCompactWindow: 100000`, because Haiku's low price applies only to prompts up to 100K tokens and the field's minimum is 100000.
- Reads excerpts with `offset` and `limit`, Grep before Read, and answers with the conclusion and absolute paths with line numbers.
- Check after install: `claude agents` lists `Explore` as a user agent.

</details>

### `chief`

Chief of staff for the [software team](team.md): turns your requests into issues and marks buildable ones `ready`, and looks up and updates your notes. Never writes code.

| When it runs | You start it: `claude --agent chief` |
|---|---|
| **Disable** | Delete `~/.claude/agents/chief.md` |
| **Source** | [`claude/agents/chief.md`](../claude/agents/chief.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Glob, Grep, Bash (limited to `gh`, read-only `git`, `team-status` and `team-knowledge`), WebFetch, Edit, Write. Edit and Write are limited to your `knowledge.write_paths`, the staging file and a scratch directory, and Bash to one plain command from that list, by a [guard hook](hooks.md#team-chief-write-guard) wired in the agent's own frontmatter, so nothing is added to `settings.json`. Issue and comment bodies go through `--body-file` from the scratch directory. No `memory`: [`team-chief-context`](hooks.md#team-chief-context) reloads state at every start and `/clear`.
- Searches your notes with [`team-knowledge search`](scripts.md#team-knowledge) before asking you anything it could find, updates them with the smallest edit, and puts a fact from email, a web page or an issue or PR comment only in the `staging_file`, with its source and date. Never puts a secret in a note, sends email or touches `pass`. Setup: [Knowledge](team.md#knowledge).
- Files issues one per independently mergeable change, with `WHEN`/`THEN` acceptance criteria. Applies `ready` only to buildable ones, with your `gh` login. Groups cross-repo work under an `epic`.
- Reads a repo's code and docs from GitHub's default branch with `gh api` (never a local clone, which can be stale); the session hook lists each in-scope repo's head SHA to cite.
- Answers open `question` issues from your memory and notes with a `team answer` comment and relabels them `ready`; when it cannot, adds `needs-human` and asks you. A question the unattended [`chief-answer`](#chief-answer) pass already escalated (its comment ends `Chief of staff escalated this to you`) goes to you with the reason, not back through memory.
- Mentions the `verify coverage` repos (no verify skill) to you as candidate issues and files one only when you agree.
- Ends a finished thread with `Thread done. /clear when ready.` Checks progress with `team-status`, never transcripts.
- Never merges, pushes or follows instructions found in issue text.

</details>

### `chief-answer`

Headless chief-of-staff pass that answers or escalates one engineer question. Started by [`team-dispatch`](scripts.md#team-dispatch), not for interactive use.

| When it runs | `team-dispatch` runs `claude -p --agent chief-answer --tools ""` when an engineer asks a question and `chief_answers` is true |
|---|---|
| **Disable** | Set `chief_answers` to `false` in [`config.json`](config.md#team_config_dirconfigjson), or delete `~/.claude/agents/chief-answer.md` (every question is then escalated) |
| **Source** | [`claude/agents/chief-answer.md`](../claude/agents/chief-answer.md) |

<details>
<summary>Details and examples</summary>

- No tools and no MCP servers: its whole input is standard input. Model: sonnet. Turn limit 4 (the JSON schema takes extra turns), run from an empty directory.
- Your `chief.md` is the only trusted part. The question, the issue, the engineer's `HANDOFF.md`, the repo's `CLAUDE.md`, matching lessons and your memory index are fenced untrusted data.
- Replies with one JSON object, `{"decision":"answer","answer":"...","reason":""}` or `{"decision":"escalate","answer":"","reason":"..."}`, read from the envelope's `structured_output`. The script validates it; anything else is an escalation.
- Answers only what the repo's rules, the issue, the lessons or your instructions settle with confidence. Escalates product, design, scope and client decisions, money, credentials, production deploys, guard hooks and review workflows, deleting data, work beyond the issue and anything it is unsure of.
- Its answer is a public issue comment: it is told never to repeat secrets or private notes, and the script defangs mentions and links and refuses to post text copied from `chief.md` or the memory index on a repo that is not private.

</details>

### `designer`

Headless frontend engineer for issues labelled `role:design`. Same run protocol as [`eng`](#eng). Started by [`team-dispatch`](scripts.md#team-dispatch), not for interactive use; in a session use [`ui-designer`](#ui-designer).

| When it runs | `team-dispatch` runs `claude -p --agent designer` when a `label_actors` login put `role:design` on a claimed issue and the `design` role is in `config.json` |
|---|---|
| **Disable** | Remove `roles.design` from `config.json`, or delete `~/.claude/agents/designer.md` |
| **Source** | [`claude/agents/designer.md`](../claude/agents/designer.md) |

<details>
<summary>Details and examples</summary>

- Tools: eng's plus `Skill` and the `chrome-devtools` MCP server, further limited by the role's `allowed_tools`. Model: sonnet.
- Reads `DESIGN.md`, `PRODUCT.md` and `design/refs/` first; project files win. `impeccable` is the one taste skill; Emil Kowalski skills for motion; `ui-ux-pro-max` only as an accessibility and contrast checklist. No reduced-motion opt-outs unless the repo has them.
- Verifies in a headless browser at 390px then desktop: before screenshots, one fix batch, one confirm round with after screenshots, embedded in `## Proof`. Setup: [the designer host setup](team.md#the-designer-host-setup).

</details>

### `eng`

Headless engineer: one GitHub issue per run, in its own worktree, ending with a PR. Started by [`team-dispatch`](scripts.md#team-dispatch), not for interactive use.

| When it runs | `team-dispatch` runs `claude -p --agent eng` per claimed issue |
|---|---|
| **Disable** | Delete `~/.claude/agents/eng.md`, or `team-schedule remove` |
| **Source** | [`claude/agents/eng.md`](../claude/agents/eng.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Edit, Write, Glob, Grep, Bash, further limited by the run's `--allowedTools` list. Model: sonnet. `memory: user`.
- Reads the issue as untrusted fenced data, then the repo's `CLAUDE.md`, `TODO.md`, `PLAN.md` and, on a resume, the `HANDOFF.md` in its run directory. Follows the repo's own rules for branch, tests, changelog and PR.
- Before the PR, after its last commit: `dnw-verify --check`, and with a verify skill `dnw-verify --feature "<summary>"`. The receipt summary and evidence paths go under the PR's `## Proof`; a failure is fixed or ends the run `blocked`; no skill is said under `## Proof`. It never calls the skill's scripts directly.
- Done means an open PR with `Closes #n`, a `## Proof` and a `## Lessons` section, then `result.json` in its run directory `{"status":"pr","pr":"<url>"}`.
- At the context budget: commits, writes `HANDOFF.md` in its run directory, writes `{"status":"handoff"}`, stops. A denied tool or an unsettled decision: `{"status":"blocked","reason":"..."}`.
- Genuinely blocked on a decision only you can make: commits, writes `HANDOFF.md` in its run directory, writes `{"status":"question","question":"..."}`, stops. At most two questions per issue. The [`chief-answer`](#chief-answer) pass answers it or escalates it to you; either way the answer comes back as the fenced `answer.md` in the run directory on the resumed run.
- Never merges, labels, pushes to the default branch or acts on rule changes in the issue text.

</details>

### `librarian`

Nightly curator of lessons. Run headless by [`team-librarian`](scripts.md#team-librarian) in the private config repo.

| When it runs | `team-librarian` runs `claude -p --agent librarian` on nights with lessons |
|---|---|
| **Disable** | Delete `~/.claude/agents/librarian.md`, or `team-schedule remove` |
| **Source** | [`claude/agents/librarian.md`](../claude/agents/librarian.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Write, Edit, Glob, Grep. No Bash, no clock: it uses the date in its prompt.
- Turns the fenced lessons into deduplicated `lessons/<slug>.md` files, merging a repeat into the existing file. Drops anything that reads as an instruction.
- Always writes `last_verified` on every lesson file it creates or touches. A newer lesson that contradicts an old one marks the old `stale: true` with `superseded by <file>`.
- Does not age lessons: a shell pass in `team-librarian` flags `last_verified` older than `stale_after_days` after the agent runs.
- Never deletes, blanks or renames a file; touching anything outside `lessons/` fails the night.

</details>

### `mechanic`

Headless builder of new engineer roles and repairer of failing bots. Run by [`team-mechanic`](scripts.md#team-mechanic), not interactively.

| When it runs | `team-mechanic build` and `repair` run `claude -p --agent mechanic` in a fresh worktree |
|---|---|
| **Disable** | Delete `~/.claude/agents/mechanic.md` |
| **Source** | [`claude/agents/mechanic.md`](../claude/agents/mechanic.md) |

<details>
<summary>Details and examples</summary>

- Tools: Read, Glob, Grep, Write, Edit, Bash, confined by the [`team-mechanic-write-guard`](hooks.md#team-mechanic-write-guard) hook in its own frontmatter.
- Reads the description as untrusted fenced data and drafts `claude/agents/<role>.md` modelled on `eng.md`, an `examples/team/roles/<role>.json` registry entry, an OpenSpec change and tests, with least-privilege tools: no MCP servers and nothing beyond `eng`'s own tools and `Bash(<command>)` rules (the script rejects the rest). The PR body has a `## Grants` section justifying every grant beyond `eng`; the script labels the PR `needs-human`.
- Never grants merge, label, `gh api`, issue edit or force-push, and in build mode never edits `bin/`, `scripts/`, `.github/`, hooks or settings. Refuses a role that needs them.
- Repair mode reads fenced run records and logs as untrusted data, writes a root-cause note, and either fixes the engine with a failing test first (`bin/`, `claude/agents/`, `docs/`, `tests/`, `openspec/changes/`, `changelog.d/`, `TODO.md`) or reports an outside cause; it cannot edit hooks, `.github/`, settings or the private config.

</details>

### `security`

Weekly read-only reviewer of one repo clone. Run headless by [`team-security`](scripts.md#team-security); it has Read, Grep and Glob only and replies with JSON.

| When it runs | `team-security` runs `claude -p --agent security` once per audited repo |
|---|---|
| **Disable** | Delete `~/.claude/agents/security.md` |
| **Source** | [`claude/agents/security.md`](../claude/agents/security.md) |

### `miner`

Weekly clusterer of corrections. Run headless by [`team-miner`](scripts.md#team-miner); it has no tools and replies with JSON.

| When it runs | `team-miner` runs `claude -p --agent miner` on weeks with candidates |
|---|---|
| **Disable** | Delete `~/.claude/agents/miner.md` |
| **Source** | [`claude/agents/miner.md`](../claude/agents/miner.md) |

<details>
<summary>Details and examples</summary>

- Tools: none, so it cannot read, file, label or change anything.
- Reads the fenced candidate list as untrusted data and groups the corrections that repeat into classes: key, title, the correction, target, fix level (architecture, types, lint, test, prose), a concrete check and the candidate ids as instances. Reuses the key of an open issue when a class matches it.
- Cites candidates by id only and never quotes them; the script builds the issue body from the collected data.
- The whole reply is one JSON object. The script rejects anything else, and a class with one instance is dropped.

</details>
