## How to work this change
- Each numbered group is one engineer run and one PR. Its `Blocked by` and `Files` lines are the plan's own blockers and declared files (this change dogfoods decision 4c): start a group only when its blockers have merged, and never run two groups at once that share a file.
- Test first in every group: write the failing cases, see them fail, then the code. Bash 3.2 and BSD tools, `#!/bin/bash`, small functions, early returns, no swallowed errors, no comments. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR`, a fake `gh` and a fake `claude` that prints canned envelopes; never the real home or the network.
- Before each PR: `./tests/run-all.sh`, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, `openspec validate --all --strict`. Each PR adds its own `changelog.d/<type-N>.md` from `scripts/changelog.sh next <type>`.

## 1. Rename chief-answer to lead-engineer (contracts first)
Blocked by: feat-45 archived. Files: `claude/agents/lead-engineer.md`, `claude/agents/chief-answer.md`, `claude/agents/chief.md`, `bin/team-dispatch`, `bin/team-lib.sh`, `bin/team-status`, `tests/team_lead_answer_test.sh`, `tests/team_lib_test.sh`, `tests/team_agents_test.sh`, `examples/team/config.json`, docs.
- [ ] 1.1 Tests: rename `tests/team_chief_answer_test.sh` to `tests/team_lead_answer_test.sh`; expect `--agent lead-engineer`, `DNW_TEAM_ROLE=lead-engineer`, the `## team answer (lead engineer)` header and the `Lead engineer escalated this to you:` suffix; all feat-45 cases otherwise unchanged
- [ ] 1.2 Tests (`team_lib_test.sh`): the `lead` object with every default; unknown `lead` key and wrong types exit 2; `chief_answers` alone is used with one deprecation line; both spellings exit 2
- [ ] 1.3 Tests (`team_agents_test.sh`): `lead-engineer.md` present with `name: lead-engineer`, `chief-answer.md` absent; `chief.md` recognises both escalation suffixes
- [ ] 1.4 Move the card, rename the shell functions and variables, add the `lead` config object and the deprecated-key mapping, update `chief.md`
- [ ] 1.5 `team-status`: `lead_answered` / `lead_escalated` beside the kept `chief_*` JSON fields; test in `team_status_test.sh`
- [ ] 1.6 Docs: `docs/team.md` (roles table, "Renamed from chief-answer" note), `docs/config.md`, `docs/skills.md`, `docs/REFERENCE.md`, `docs/scripts.md`, `docs/operations.md`, `README.md`, `examples/team/config.json`; installer managed set checked

## 2. Plan schema, validator and checklist
Blocked by: 1. Files: `bin/team-lib.sh`, `tests/team_plan_test.sh`.
- [ ] 2.1 Tests: `team_plan_validate` accepts a well-formed reply; rejects an extra key, a missing issue field, a change path outside `openspec/changes/<id>/`, a `change` for a repo without `openspec/config.yaml`, a reply over 200 KB and a string holding the fence token, each with a `plan reply invalid` reason
- [ ] 2.2 Implement `team_plan_validate` and the plan JSON schema file used for `--json-schema`
- [ ] 2.3 Tests: `team_plan_check` findings for an uncovered requirement, an unmapped current-phase requirement, missing `WHEN ... THEN`, empty proof, too many files, too many acceptance bullets, too many issues, unknown role, unknown blocker, a cycle, a phase-1 issue not waiting for the contracts issue, two contracts issues, two unordered issues sharing a file; a clean plan passes
- [ ] 2.4 Implement `team_plan_check` (pure jq over the plan, the approved epic's requirement ids and the config)

## 3. Epic hand-off and planning pass
Blocked by: 2. Files: `bin/team-dispatch`, `bin/team-lib.sh` (label table only), `claude/agents/lead-engineer.md`, `tests/team_epic_test.sh`.
- [ ] 3.1 Tests: `plan` is in `team_label_spec`; a trusted `plan` epic creates an epic record with the approved text; an untrusted `plan` is skipped; an edit after `plan` gives `needs-human` and one comment; no `## Requirements` gives `needs-human` and no `claude` call
- [ ] 3.2 Implement the epic scan, trust check and epic record (atomic writes, state `planning`)
- [ ] 3.3 Tests: the planning `claude` call has the expected flags, `--tools` with web tools on a public repo and without on a private repo (and with `lead.web_on_private`), runs in the checkout, input has the fenced epic and role list and none of `chief.md`, memory index or lesson text; a timeout and an invalid reply are recorded as failed rounds; the checkout is removed
- [ ] 3.4 Implement the checkout, input builder and pass; add the `## Planning` section to `lead-engineer.md` (test in `team_agents_test.sh` for its key rules)

## 4. Chief plan check and revisions
Blocked by: 3. Files: `bin/team-dispatch`, `claude/agents/chief-plan-check.md`, `bin/dnw-apply`, `tests/team_epic_test.sh`, `tests/team_agents_test.sh`, `tests/apply_test.sh`.
- [ ] 4.1 Tests: checklist failure skips the model check and starts a revision with the findings; chief check `pass` is recorded and the `## team plan (phase 1, round 1)` comment is posted neutralised; an invalid check reply is a `fail`; a third failed check sets `blocked`, adds `needs-human` with findings and sends one DM; no owner approval is requested at any point
- [ ] 4.2 Implement the check pass, round counting and the plan comment
- [ ] 4.3 Tests: `chief-plan-check.md` exists, declares no tools, holds the judgement rules; `dnw-apply` alerts on it and on `lead-engineer.md`
- [ ] 4.4 Write the card; add both cards to the `dnw-apply` alert list

## 5. Issue creation, blocker-gated ready and file overlap
Blocked by: 4. Files: `bin/team-dispatch`, `tests/team_epic_test.sh`.
- [ ] 5.1 Tests: a passed phase creates every issue with the expected body sections, the contracts issue carries `## Change files`, a `role:design` label is applied, no `ready`; an interrupted creation creates only the missing ones; nothing gets `ready` until all exist
- [ ] 5.2 Implement creation from the validated plan
- [ ] 5.3 Tests: `ready` added once every blocker's PR merged; not while a blocker is open, the epic is `paused`, `blocked` or `checking`; never on an issue outside the record; a blocker closed unmerged triggers a re-plan
- [ ] 5.4 Implement the readiness step in the tick, after resumes and before new claims
- [ ] 5.5 Tests: a `ready` epic issue sharing a declared file with a running issue of the same epic is skipped with a log line; issues outside epics unaffected
- [ ] 5.6 Implement the overlap check in `consider`

## 6. Phases, phase verifier and re-plans
Blocked by: 5, feat-53 merged. Files: `bin/team-dispatch`, `tests/team_epic_test.sh`.
- [ ] 6.1 Tests: a phase at the finish line runs the feat-53 verifier on the default branch head with the epic requirements fenced; `PASS` sends one progress DM and starts the next phase's planning with Lessons and notes; the last phase closes the epic; `FAIL` starts a re-plan; `NO-WAY-TO-RUN` gives `blocked`, `needs-human` and a DM
- [ ] 6.2 Implement phase completion and the phase verifier call
- [ ] 6.3 Tests: `fix attempts exhausted`, another blocked or failed child, and a blocker closed unmerged each start a re-plan with the trigger fenced and merged issues fixed; the re-plan is checked in full with a fresh revision count; dropped unbuilt issues are closed as not planned with a link; an escalated question starts nothing
- [ ] 6.4 Implement the re-plan triggers

## 7. Epic budget
Blocked by: 6. Files: `bin/team-dispatch`, `bin/team-status`, `tests/team_epic_test.sh`, `tests/team_status_test.sh`.
- [ ] 7.1 Tests: each run kind increments `runs` and tokens from its envelope; a run without usage counts with a log line; reaching either key launches nothing, sets `paused`, adds `needs-human` with counts and sends one DM; running work is not stopped; removing `needs-human` with raised keys resumes the previous state
- [ ] 7.2 Implement the counters and the pre-launch check
- [ ] 7.3 Tests and implementation: `team-status` `planned epics` lines and `--json` epic records without the approved text

## 8. Security engineer role
Blocked by: 4, feat-50 merged. Files: `claude/agents/security-eng.md`, `bin/team-lib.sh`, `bin/dnw-apply`, `examples/team/config.json`, `tests/team_lib_test.sh`, `tests/team_agents_test.sh`, `tests/team_roles_test.sh`, `tests/apply_test.sh`, `docs/skills.md`, `docs/config.md`.
- [ ] 8.1 Tests: `security-eng` with `allowed_tools` outside `eng_allowed_tools` or with `mcp_servers` exits 2; a subset passes; the example config loads with the role
- [ ] 8.2 Implement the subset check (reuse feat-54's helper if it has landed)
- [ ] 8.3 Tests: card exists with `name: security-eng`, holds the failing-test-first and no-exploit-detail rules; an issue labelled `role:security-eng` runs `--agent security-eng`; `dnw-apply` alerts on the card; the feat-51 `security` card is unchanged
- [ ] 8.4 Write the card, the example registry entry, the alert-list line and its doc cards

## 9. PR size cap
Blocked by: 7, 8. Files: `bin/team-dispatch`, `bin/team-lib.sh`, `claude/agents/lead-engineer.md`, `tests/team_pr_size_test.sh`, `tests/team_lib_test.sh`, `examples/team/config.json`.
- [ ] 9.1 Tests: `pr_max_lines` and `pr_size_exclude` defaults and validation; a 1,240-line PR fails with `pr too large: 1240 lines, split it`; excluded globs leave fixtures out; a ship repo gets a fix attempt with the split instruction, a non-ship repo `needs-human`; a `gh` failure holds; `## Remaining` in an epic issue's fixed PR triggers a re-plan; the checklist fails `est_lines` over the cap
- [ ] 9.2 Implement the size gate in finalisation, the `est_lines` field and check, and the split rule in the lead card

## 10. Boundary design review
Blocked by: 9. Files: `bin/team-dispatch`, `bin/team-lib.sh`, `tests/team_epic_test.sh`, `tests/team_lib_test.sh`.
- [ ] 10.1 Tests: `boundary_globs` and `review_seconds` defaults; a boundary issue gets a design-mode reviewer pass with `--tools ""` and the fenced epic, body and change files; `ready` only after `PASS`; `FAIL` is a revision round; an invalid reply is `FAIL`; a non-boundary issue is not reviewed; the threat-model finding still fires first when feat-56 is present
- [ ] 10.2 Implement the design-mode pass and the readiness hold

## 11. Review before push
Blocked by: 10. Files: `bin/team-dispatch`, `claude/agents/eng.md`, `claude/agents/designer.md`, `claude/agents/security-eng.md`, `tests/team_prepush_test.sh`, `tests/team_agents_test.sh`.
- [ ] 11.1 Tests: a `review` result starts the reviewer pass and the gate checks in parallel; both pass resumes the engineer to push; a `FAIL` or failing check resumes with `failure.md` and counts an attempt; a third failure outside a ship repo gives `needs-human`; a moved head is refused; the merge gate still needs the final-head review label; cards tell the engineer to stop at `review` before pushing
- [ ] 11.2 Implement the `review` status, the parallel launch, `prepush.commit` and the resume; update the cards (feat-56's host push replaces the resume-to-push step when it lands)

## 12. Chief card, docs and diagram
Blocked by: 6, 7, 8, 11. Files: `claude/agents/chief.md`, `docs/team.md`, `docs/config.md`, `docs/skills.md`, `docs/REFERENCE.md`, `docs/diagrams/software-team*.html` and SVGs, `README.md`, `TODO.md`, `PLAN.md`.
- [ ] 12.1 Tests (`team_agents_test.sh`): `chief.md` tells the chief to file big work as an epic with `## Requirements` and apply `plan`, keeps `ready` off epics, and says plans need no owner sign-off
- [ ] 12.2 Update `chief.md` (auditor findings go to the lead as an epic, without evidence for public repos); `docs/team.md` gets "Planned epics" (flow, labels, phases, budget, security model additions); `docs/config.md` the `lead`, size, boundary and review keys; `docs/team.md` the overlap rule with the #101, #103, #104 reason; redraw the software-team diagram with the lead between chief and engineers
- [ ] 12.3 Changelog fragment, TODO and PLAN current state
