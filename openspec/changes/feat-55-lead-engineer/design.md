## Approach
Same shape as everything else in the team: bash, `gh` and `jq` decide; a model runs only when there is a plan to write or check; every model reply is one validated JSON object; every write to GitHub is made by the dispatcher from that object. No new timer or top-level command. An epic gets a record in the team state directory beside the run records, and each dispatcher tick advances planned epics one step, after the resume pass and before new claims.

```
owner -> chief ──epic + `plan` label──> dispatcher ──planning pass──> lead-engineer (read-only + web)
                                            │  <── plan JSON ──┘
                                            ├─ bash checklist ─┐
                                            ├─ chief check pass (no tools) ─> pass | fail (<=2 revisions) -> needs-human + DM
                                            ├─ create phase issues (not ready) ─ ready when blockers merged, no file overlap
                                            ├─ engineers build ─ feat-53 merge/deploy/verify/fix attempts
                                            └─ phase done ─> feat-53 verifier end to end ─> DM, plan next phase
```

## Rename
- `claude/agents/chief-answer.md` becomes `claude/agents/lead-engineer.md`, `name: lead-engineer`. The body keeps every feat-45 rule for answering and adds a `## Planning` section. The dispatcher picks the mode by its prompt and by `--tools`; the card says which input belongs to which mode.
- Answer mode is unchanged in behaviour: `--tools ""`, `--strict-mcp-config`, the `{"decision","answer","reason"}` schema, the pre-model escalation list, the public-repo leak check, the zero-width neutralising, the record-bound answer. Only names change: `DNW_TEAM_ROLE=lead-engineer`, comment header `## team answer (lead engineer)`, escalation suffix `Lead engineer escalated this to you: <reason>`, log lines `lead-engineer: <decision> in=.. out=..`.
- Shell names: `chief_consult`, `chief_run`, `CHIEF_*` and friends become `lead_*` / `LEAD_*`. Tests: `tests/team_chief_answer_test.sh` becomes `tests/team_lead_answer_test.sh` with the same cases plus the migration cases.
- Migration: `team_config_load` reads `lead.answers` and `lead.answer_seconds`; when only `chief_answers` or `chief_answer_seconds` is set it uses the value and logs `team: config: chief_answers is deprecated, use lead.answers` once per process; when both spellings are set it exits 2 with `team: config: set lead.answers or chief_answers, not both`. The interactive chief card recognises both escalation suffixes, because open `question` issues from before the rename carry the old one. `docs/team.md` gets a "Renamed from chief-answer" note: what changed, that the old keys still work, and that the installed `~/.claude/agents/chief-answer.md` is unused and can be removed by hand (the installer never deletes).
- `team-status` reports `lead answered` / `lead escalated` counts; its JSON keeps the old `chief_answered` / `chief_escalated` fields for one release beside the new ones, since `team-watch` reads them.

## Config
One new strict object in the private `config.json`, every key optional:

| Key | Default | Meaning |
|---|---|---|
| `lead.answers` | `true` | feat-45 `chief_answers` |
| `lead.answer_seconds` | `300` | feat-45 `chief_answer_seconds` |
| `lead.plan_minutes` | `20` | Wall clock for one planning pass |
| `lead.check_seconds` | `300` | Wall clock for one chief check pass |
| `lead.phase_issues` | `5` | Most issues in one phase; a plan over it fails the checklist |
| `lead.max_files_per_issue` | `10` | Size limit: declared files per issue |
| `lead.max_acceptance_per_issue` | `8` | Size limit: acceptance bullets per issue |
| `lead.epic_max_runs` | `40` | Model runs per epic, every kind |
| `lead.epic_max_tokens` | `20000000` | Input plus output tokens per epic, every kind |
| `lead.web_on_private` | `false` | Allow `WebFetch` and `WebSearch` in planning passes on private repos |
| `pr_max_lines` | `500` | Most changed lines (additions plus deletions, tests and docs included) in one engineer PR |
| `pr_size_exclude` | `[]` | Globs left out of the count, for generated fixtures and lockfiles |
| `boundary_globs` | `["bin/team-*","claude/hooks/**","claude/agents/**","install.sh","install.ps1"]` | Declared files that need a design review before code |
| `review_seconds` | `600` | Wall clock for one design or pre-push reviewer pass |

The size, boundary and review keys are top level, not under `lead`, because they apply to every engineer PR, planned or not.

The revision cap is fixed at 2 (owner decision 4d), not a key. Unknown keys and wrong types exit 2 like every other team key. A config without `lead` behaves as today plus the planning path, which does nothing until an epic is labelled `plan`.

## Epic hand-off
- The chief files the epic as today (`epic` label, goal, design), with a new mandatory `## Requirements` section: numbered `R1.` .. `Rn.` lines, each one observable outcome the owner asked for, plus `## Assumptions` under feat-49's rule. Then it applies `plan` (chief card: big work goes through the lead; `ready` still never goes on an epic).
- The `plan` label joins `team_label_spec` (so the chief hook creates it). Trust is the `ready` rule reused: the latest `plan` labelling event must be by a `label_actors` login, and an epic whose title or body was edited at or after that event is skipped until `plan` is applied again. The text read at that check is kept in the epic record as the approved epic text, exactly like an issue's approved text; every later pass uses the kept copy.
- An epic without a parseable `## Requirements` list gets `needs-human` and a comment saying so, with no model run.

## Planning pass
- **Checkout**: a detached worktree of the target repo's default branch from the dispatcher's clone cache, under `<state>/epics/<key>.co`, read-only by convention (the pass has no write tool). Removed when the pass ends.
- **Command**: `claude -p --agent lead-engineer --tools "Read,Grep,Glob,WebFetch,WebSearch" --strict-mcp-config --disable-slash-commands --permission-mode dontAsk --output-format json --json-schema <plan schema>`, with `--add-dir` of the checkout only, under the per-run deny list (no `Bash`, `Edit`, `Write`, no reads under `~/.claude`, `~/.ssh`, the team config dir or the state dir outside the checkout). Private repo and `lead.web_on_private` false: `--tools "Read,Grep,Glob"`. Bounded by `lead.plan_minutes`.
- **Input on stdin**, every part fenced as untrusted data with a per-pass fence: the approved epic text; for a re-plan, the current plan, the merged children's PR `## Proof` and `## Lessons`, the verifier notes, and the trigger (failed check findings, exhausted fix attempts with their failure outputs, a blocked run's reason); the list of configured roles (name and one-line description from the agent card) so the lead can only assign roles that exist. It receives none of the owner's private notes, memory index, `chief.md` or lessons, because it holds web tools: a prompt-injected fetch could carry anything in its context out in a URL. Owner intent reaches the lead only through the epic the chief wrote.
- **Method**: the card tells the lead to follow the research skill's steps 0-6 inside its limits: intake from the epic (source, target, done, out of scope), inventory and mining from the checkout, patterns to mirror with `file:line`, external research with cited sources when the epic needs it, then the change. It does not run commands, so "capture real behaviour" becomes a test-first task for the engineer, marked `unverified`, as the skill already allows.
- **Output** (`structured_output`, checked by `team_plan_validate`, bounded to 200 KB):

```json
{
  "phases": [{"n": 1, "goal": "...", "requirements": ["R1","R3"]}, {"n": 2, "goal": "...", "requirements": ["R2"]}],
  "phase": 1,
  "change": {"id": "feat-x-...", "files": [{"path": "openspec/changes/feat-x/proposal.md", "content": "..."}]},
  "issues": [{
    "ref": "a", "title": "...", "goal": "...", "requirements": ["R1"],
    "acceptance": ["WHEN ... THEN ..."], "proof": "test | verify-skill | screenshot | command: <cmd>",
    "role": "eng", "blockers": [], "files": ["src/types.ts"], "est_lines": 180, "contract": true,
    "context": "...", "out_of_scope": "..."
  }],
  "notes": "..."
}
```

  `phases` covers every requirement once in outline; only `issues` of the current `phase` are detailed. `ref` is plan-local; blockers name refs of this or earlier phases (resolved by the dispatcher to issue numbers). `change` is present only for a repo with `openspec/config.yaml`; every path must sit under `openspec/changes/<id>/` and be one of `proposal.md`, `design.md`, `tasks.md` or `specs/<capability>/spec.md`.

## How a lead that cannot write produces an OpenSpec change
Chosen: the change files ride in the phase's first issue. The dispatcher puts them in that issue's body as fenced code blocks under `## Change files` and the issue's acceptance says: write these files exactly, run `openspec validate <id> --strict`, fix only what validation requires, open the PR. That issue is the phase's contracts issue (owner decision 4b: types, API shapes and the spec land first), every other issue of the phase lists it as a blocker, and it goes through the normal engineer run, review and merge gates. The change is then on the default branch before any code that implements it, which is what the repo's OpenSpec rules already ask for. For later phases the lead returns a change delta (an updated `tasks.md` and any new spec delta) that the phase's first issue applies.
Rejected: the dispatcher writes and commits the files itself. It would need a push path and an `openspec` binary on the dispatcher host (the stack is bash, `gh` and `jq`), and it would put a model-written commit on a branch with no engineer run, review or proof behind it.
Rejected: plan only in the epic body. It loses the repo's OpenSpec gate and the spec trail the engineers read.
A repo without `openspec/config.yaml` gets no change; the plan lives in the epic comment and the issues only.

## Security engineer role
- A feat-50 registry entry, shipped in `examples/team/config.json`: `"security-eng": {"agent": "security-eng", "label": "role:security-eng", "proof": null}`, with `allowed_tools` omitted (so it defaults to `eng_allowed_tools`) or narrowed.
- `team_config_load` adds one rule on top of feat-50's validation: for the role `security-eng`, every `allowed_tools` entry must also be in `eng_allowed_tools`, and `mcp_servers` must be absent. Wider grants exit 2. feat-54's subset rule for drafted roles is the same check; whichever lands second reuses the other's helper.
- `claude/agents/security-eng.md` is `eng.md` plus: read the finding or the security acceptance first, fix the cause at the first place it goes wrong, add a test that fails on the finding before the fix, prefer the repo's existing auth, validation and escaping helpers, and in a public repo never put exploit detail, secrets or the auditor's evidence in a commit, PR body or Lessons line (name the class and the fix only).
- The lead assigns `security-eng` when an issue fixes an auditor finding or builds something security-sensitive (auth, sessions, permissions, secrets handling, input parsing at a trust boundary, crypto). The checklist treats it like any configured role; an unconfigured `security-eng` fails the checklist like any unknown role.
- The auditor's own `security` issues stay never-`ready` and are not touched by the dispatcher; the lead's fix issues are new issues that link them.

## PR size cap
Why: the team PRs of the last days ran 2,000 to 2,900 changed lines and took 3 to 4 review rounds each; a reviewer finds less per pass in a big diff and each round re-reads all of it.
- **At plan time**: each issue carries `est_lines`, the lead's estimate of changed lines including tests and docs. The checklist fails an issue whose `est_lines` exceeds `pr_max_lines`. The card tells the lead to split by contract, then by layer, then by test group, never into an issue that leaves the build red.
- **At the gate**: when a run is finalised as `pr` (after the Lessons check, before the feat-48 proof gate and the verifier), the dispatcher reads `gh pr view --json files` (per-file `additions` and `deletions`) and sums the files that match no `pr_size_exclude` glob (bash `case` patterns, so `**` is treated as `*`). Over `pr_max_lines`: reason `pr too large: <n> lines, split it`. A PR is never merged over the cap, whoever labels it.
- **What the failure does**: in a repo with a feat-53 ship entry that merges it is a fix-attempt trigger. The `failure.md` says: keep the first self-contained part on this branch within the cap, revert the rest from the branch, list it under `## Remaining` in `pr-body.md`, and the dispatcher passes `## Remaining` to the lead as a re-plan trigger when the issue is in an epic (outside an epic, the chief sees it in the needs-human comment if the attempt fails). Elsewhere, `needs-human` with the reason.
- The count uses GitHub's numbers, never a diff the run produced.

## Boundary design review
- After a plan passes the chief check, every current-phase issue whose declared files match `boundary_globs` gets one reviewer pass in design mode before it can become `ready`. Input, fenced: the approved epic, the issue body the dispatcher built, and the phase's change files (proposal, design, spec deltas, tasks). No checkout and no code.
- The pass reuses the reviewer launch plumbing with `--tools ""` and a design-mode prompt and schema: `{"verdict":"PASS"|"FAIL","findings":[{"issue":"<ref>","problem":"..."}],"summary":"..."}`. It judges whether the design is safe and sound for a boundary change: what the agent can write, what the host trusts afterwards, failure modes, rollback. feat-56's checklist finding (`threat model missing for boundary files`) runs first and costs no model call; this pass reads the threat model the finding demanded.
- `PASS` is recorded per issue. `FAIL` is a failed check round for the plan (findings to the lead, same cap of 2 revisions, then `needs-human` and a DM). Non-boundary issues of the same phase are not held back by a boundary issue's review unless they are blocked by it.
- An issue outside an epic whose body declares no files is never design-reviewed; boundary work is expected to come through the lead. Open question 9.

## Review before push
- Today an engineer pushes and opens the PR, then CI and `claude-review` run, and every review round costs a CI run and a push. Now an engineer that has finished its change and its own tests commits and writes `result.json` `{"status":"review","commit":"<sha>"}`, without pushing.
- The dispatcher then starts, in parallel and both counted against `concurrency`: the independent reviewer pass on that commit (diff against the merge base, read from the worktree today and from the verified bundle once feat-56 lands, fenced, `--tools ""`, the reviewer's existing verdict schema), and the feat-48 gate checks on that commit in its sandbox. Both bounded by `review_seconds` and the gate's own limit.
- Both pass: the record notes `prepush.commit` and the engineer is resumed with the instruction to push and open the PR (after feat-56, the host pushes the bundle and opens the PR from `pr-body.md`). A commit other than `prepush.commit` at push time is refused as `head changed after review`.
- A review `FAIL` or a failing check: the engineer is resumed with the findings in `failure.md` as fenced data. In a ship repo this is a feat-53 fix attempt and uses its cap; elsewhere it uses the same counter in the run record, capped at 3, then `needs-human`.
- The final-head review after CI is unchanged and remains what the merge gate requires. The pre-push pass never applies `REVIEWED` and never stands in for it.
- A repo with no reviewer configured (CI review only) still gets the pre-push pass: it uses the dispatcher's reviewer card, which is what runs in repos without CI review today.

## Plan state
- Authoritative: `<state>/epics/<owner>__<repo>#<n>.json`, written atomically like run records. Holds the approved epic text, `state` (`planning`, `checking`, `revising`, `building`, `phase-verify`, `paused`, `done`, `blocked`), the phase number, the outline, the current phase's issues with their numbers, blockers, files and role, every check result (checklist and model verdict, with round and time), the revision count for the current plan, and the budget counters.
- Public mirror: one epic comment per plan or re-plan, headed `## team plan (phase <k>, round <r>)`, with the issue list, the requirement map and the check result, redacted and neutralised like chief answers. The dispatcher never reads it back; it is for the owner and the chief.
- Engineers find their epic as today (`Part of #N`) and read the plan comment as untrusted data.

## Plan check
1. **Checklist in bash** (`team_plan_check`): every `Rn` of the approved epic appears in at least one outline phase, and every requirement assigned to the current phase maps to at least one current issue; every issue has at least one `WHEN ... THEN ...` acceptance bullet and a non-empty proof method; files and acceptance within the size keys; `est_lines` at most `pr_max_lines`; at most `lead.phase_issues` issues; roles configured; blockers acyclic and resolvable; in phase 1 of an OpenSpec repo, exactly one `contract: true` issue that carries the change files and blocks every other phase-1 issue; no two issues without a blocker path between them declare the same file (they could run together, so the plan must order them). A failure here costs no model call.
2. **Chief check pass**: `claude -p --agent chief-plan-check --tools "" --strict-mcp-config ...` with the approved epic and the plan fenced, bounded by `lead.check_seconds`. It answers `{"verdict":"pass"|"fail","findings":[{"requirement":"R2","issue":"b","problem":"..."}],"summary":"..."}`, judging what the checklist cannot: does each mapped issue actually deliver its requirement, does anything contradict the epic's out-of-scope or assumptions, is the proof method able to show the acceptance. Anything but that exact object is a `fail` with reason `chief check reply invalid`.
3. Both results are recorded and posted in the plan comment. Pass: issues are created. Fail: the findings go to the lead as the trigger of a revision pass. A third failed check of one plan (2 revisions) sets `blocked`, adds `needs-human` to the epic with the last findings, and DMs the owner. Every re-plan restarts the count and is checked again in full.
The check is a separate card, not the interactive `chief.md`, because that card is written for a live session with hooks and tools; the plan-check card holds only the checklist rules and the owner-intent judgement.

## Issues and readiness
- On a passed check the dispatcher creates each current-phase issue with `gh issue create --body-file` from a body it builds from the JSON (never free text from the lead in the title beyond the `title` field, clipped): `Part of #<epic>`, `## Goal`, `## Acceptance`, `## Proof`, `## Context`, `## Blocked by` (issue numbers), `## Files`, `## Out of scope`, and for the contracts issue `## Change files`. It applies the role label (feat-50) when the role is not `eng`. It records each number and ticks nothing in the epic body (the epic text stays bound to the `plan` approval); progress is in the plan comment and `team-status`.
- Creation is idempotent: the record holds the refs already created, and a tick that crashed half way creates only the missing ones.
- Each tick, for each `building` epic: an issue gets `ready` when every blocker's PR has merged (read from GitHub; a blocker closed without a merged PR is a re-plan trigger) and the epic is not `paused` or `blocked`. The `ready` is applied with the dispatcher's `gh` login, which is the owner's (`label_actors`), and its event time binds the issue text exactly as an owner's `ready` does.
- File overlap (owner decision 10, reaffirmed): `consider` skips, with a log line, a `ready` issue whose declared files intersect those of any running, handed-off, in-review or unmerged-PR record in the same repo, epic or not. Declared files come from the epic record, never from the issue body; an issue outside an epic declares none and is unaffected. Why: #101, #103 and #104 each had to be re-merged after parallel team PRs touched the same files. A record counts until its PR merges or closes, not only while the engineer runs, because the conflict appears at merge time.

## Phases and re-plans
- A phase is done when every issue of it is at the finish line: feat-53 `verified` in a repo with a ship entry that deploys, merged otherwise.
- Phase-end check: one feat-53 verifier pass on a checkout of the default branch head (pre-merge mode against the merged state, or live mode when the repo has a live target), with the approved epic's requirements for the phases done so far and every phase issue's acceptance as the feature description. Its verdict is recorded on the epic. `PASS`/`PASS+NOTES`: one DM (`<repo> epic #<n>: phase <k> of <m> done, <summary>`), then the planning pass for phase k+1 with the merged Lessons and verifier notes as input; after the last phase the epic is `done`, gets a closing comment and is closed. `FAIL`: a re-plan of the phase with the report as the trigger. `NO-WAY-TO-RUN`: `needs-human` on the epic, DM, `blocked`.
- Re-plan triggers inside a phase: a child concluded `blocked` with `fix attempts exhausted` (feat-53), any other `blocked` or `failed` child run, a blocker closed unmerged, the phase-end `FAIL`. The child keeps its `needs-human`; the lead plans the rest of the phase (it may replace, split or drop unbuilt issues and add new ones; built and merged ones are fixed facts), the chief re-checks, superseded unbuilt issues are closed `not planned` by the dispatcher with a comment pointing at the new plan comment.
- An escalated engineer question in an epic child stays the owner's, as today; it is not a re-plan trigger.

## Budget
- Every model run for an epic increments `runs` and adds tokens from its result envelope (`usage` input, cache and output tokens, as `chief_usage` reads today): planning and check passes directly; engineer runs, resumes, fix attempts and verifier passes of child issues when their record finalises.
- Before launching any of those for an epic the dispatcher compares the counters with the keys. Over either: no launch, epic `paused`, `needs-human` on the epic with the counts, one DM. Running work is never killed. The owner resumes by raising the key or removing `needs-human` (the dispatcher then lifts `paused` and allows one more phase's worth of runs only if the counters are back under the keys).

## Status
`team-status` adds a `planned epics` section: `<repo>#<n> phase <k>/<m> <state> check=<pass|fail r<n>> runs=<used>/<max> tokens=<used>/<max>`, and `--json` carries the epic records minus the approved text.

## Security model
- **Trust**: an epic is planned only when a label actor applied `plan`, and only its text at that moment is used. Children inherit that trust: the dispatcher applies `ready` only to issues it created for such an epic, only after a passed check. An outsider's issue that says `Part of #<epic>` is not in the record and is never touched.
- **The lead**: no write tools, no Bash, no MCP servers, no credentials in its environment, no private notes in its input. Its reply is data: the dispatcher builds every issue body, label and comment from validated fields, neutralises mentions and links in the public comment, and refuses a reply holding the fence token. Change file paths are checked against the allowed set, so the lead cannot smuggle a workflow or hook file into the contracts issue. The engineer receives the change files as approved issue text and still runs under its deny list; `.github/` and guard files stay out of reach as today.
- **Web**: on by default for public repos, off for private repos unless the owner opts in, because the checkout of a private repo is the one secret the planning pass holds.
- **Labels**: the dispatcher already labels (`claimed:eng`, `question`, `needs-human`); this adds `ready` and role labels on issues it created, and `needs-human` on epics. It never applies `REVIEWED`, never labels an issue it did not create, never touches `plan`.

## Composition with in-flight changes
- **feat-45** (chief answers, unarchived): the requirements this change renames live only in its delta. Order: archive feat-45 before feat-55; on archive the rename requirement here is folded into feat-45's archived requirements (names and keys), as feat-53 does with feat-39's scope requirement.
- **feat-53** (done means live, unarchived): reused unchanged for merge, deploy, verifier and fix attempts. Phase-end uses its verifier with a different input (epic requirements instead of one issue). Pending rename `verifier` -> `tester`: the requirement here says "the feat-53 verifier"; whichever lands second updates the name. `fix attempts exhausted` is the reason prefix this change keys on, so a rename of that prefix breaks the trigger and must update both.
- **feat-50** (roles, PR #101): the lead assigns `role` per issue from the configured registry; the dispatcher applies the label as a label actor so feat-50's routing trusts it.
- **feat-51** (security auditor): settled by the owner (decision 6). The weekly auditor stays as feat-51 builds it: read-only, card `security`, script `team-security`, findings never `ready`. This change adds a separate writing role `security-eng`. Naming: feat-51's card already takes `security`, and the owner's preferred split (auditor card renamed `security-auditor`, role `security`) would rename a file feat-51 owns, which is out of scope here; so the role is `security-eng`, label `role:security-eng`. If feat-51 later renames its card, this role keeps its name. Conflict note: decision 5 called the auditor a role the lead assigns; it is not routable, and only `security-eng` is. Auditor findings reach the lead only through an epic the chief writes; for a public repo the findings are in the private report, so the chief must describe the fix in the epic without the finding's evidence, and the lead never reads the report.
- **feat-56** (trust boundary, spec in flight): its threat-model checklist finding runs before the boundary design review; its bundle is what the pre-push review reads once it lands, and after it the host, not the engineer, pushes once the pre-push round passes. Its boundary list and this change's `boundary_globs` should become one list; until then both apply.
- **feat-52** (mechanic, PR #104): failure reasons here use fixed prefixes (`plan check failed`, `plan reply invalid`, `epic over budget`, `phase verify failed`, `phase verify unavailable`) so `team-mechanic repair` can group them. A role the mechanic adds becomes assignable once it is in the registry.
- **feat-54** (miner skills, in progress): its drafted roles join the registry and become assignable the same way. It has the dispatcher apply `REVIEWED` to miner draft PRs; this change applies only `ready`, role labels and `needs-human`, never `REVIEWED`. Lead and chief check passes write run usage the miner may read; no other contact.
- **feat-49** (chief no-ask): the epic's `## Assumptions` follow its rule; the chief applies `plan` without asking under the same rule, which is decision 2.

## Failure modes
| Failure | Result |
|---|---|
| Planning pass times out, crashes or replies invalid JSON | Counts as a failed check round (`plan reply invalid`); after the cap, `needs-human` + DM |
| Epic edited after `plan` | Skipped; `needs-human` with a comment once; `plan` again re-approves |
| `gh issue create` fails half way | Created refs kept in the record; next tick creates the rest; no issue gets `ready` until all exist |
| Blocker closed unmerged | Re-plan trigger |
| Dispatcher host moves | Epic records move with the state directory, like runs; claims stay per host |
| Budget exceeded mid-phase | Running work finishes; nothing new starts |
| PR over `pr_max_lines` | Fix attempt "split it" in a ship repo, `needs-human` elsewhere; never merged |
| Design review `FAIL` | Revision round for the plan; the boundary issue stays not `ready` |
| Pre-push review or check fails | Engineer resumed with findings; counts as a fix attempt |

## Tests
Plain bash suites with a fake `gh` and a fake `claude` that prints canned envelopes: `tests/team_lead_answer_test.sh` (renamed), `tests/team_plan_test.sh` (config, validator, checklist), `tests/team_epic_test.sh` (hand-off, passes, creation, readiness, overlap, phases, re-plan, budget), plus cases in `team_lib_test.sh`, `team_agents_test.sh`, `team_status_test.sh`, `apply_test.sh`.

## Open questions
1. **Where plan state lives.** Proposed: the local epic record is authoritative and the epic comment is a write-only mirror. That ties an epic to one host like runs are. Alternative: a plan file in the private config repo, which survives a host move but adds a git write per tick. Unsettled.
2. **Contracts issue size.** A phase's change files plus the contracts work may not fit one engineer run or the 65 536-character issue body limit. Proposed: the checklist fails a plan whose change files exceed 40 000 characters, and the lead must move detail into later phases. The right number needs a real plan to measure.
3. **Security role.** Settled (decision 6): a separate writing role `security-eng`, tools a subset of `eng_allowed_tools`; see Security engineer role.
4. **Engineer token usage.** The budget counts engineer tokens from their result envelope; whether the engineer run's JSON output carries `usage` in every outcome (handoff, question, timeout) is not settled from the code. A run without usage counts as a run only, with a log line.
5. **Phase-end verifier input.** feat-53's verifier takes one PR head and a diff; the phase check runs on the default branch with no single diff. Proposed: the diff from the phase's start commit to the head. Needs a check against feat-53's final input contract.
6. **Lessons in the planning pass.** Excluded because they live in the private config repo and the pass has web tools. Repo-scoped lessons that passed the public-safety check could be safe to include; not decided.
7. **Who decides epic versus single issue.** Left to the chief's judgement (more than about 2 issues, or a new contract). A size rule could be added later.
8. **Boundary globs per repo.** `boundary_globs` is one list for the fleet, and its default fits this repo's layout. Other repos may need their own boundaries (auth modules, migrations); a per-repo map, or reading them from the target repo's `.claude/team.json` by sha (feat-56's trusted read), is not decided.
9. **Boundary work outside an epic.** A single issue the chief files straight to `ready` declares no files, so it gets no design review. Either the chief must route boundary work through the lead, or the dispatcher must infer touched files; not decided.
10. **Fix commits after a failed pre-push review.** Proposed: every fix round asks for a full review of the new commit. A cheaper option reviews only the fix diff when the earlier findings were all minor; not decided.
