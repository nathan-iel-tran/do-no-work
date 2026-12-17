## ADDED Requirements

### Requirement: Team label table
`bin/team-lib.sh` SHALL define the colour and description of the team labels `ready`, `question`, `needs-human`, `claimed:eng` and `epic` in one function, `team_label_spec <name>`, which prints `<color><TAB><description>` and exits 1 for any other name. `bin/team-dispatch` SHALL take the colour and description for every label it creates from this function.

#### Scenario: Known and unknown label
- **WHEN** `team_label_spec claimed:eng` runs
- **THEN** it prints `1d76db`, a tab and `Claimed by the team dispatcher`
- **WHEN** `team_label_spec nothing` runs
- **THEN** it prints nothing and exits 1

### Requirement: Chief hook ensures the team labels
When the chief session starts, `claude/hooks/team-chief-context.sh` SHALL, for each in-scope repo (the repos the verify coverage uses), list the repo's labels with `gh label list` and create each missing one of `ready`, `question`, `needs-human`, `claimed:eng` and `epic` with `gh label create` and the colour and description from `team_label_spec`, never with `--force`. A label whose name matches an existing one without regard to case SHALL count as present. A repo whose labels were all ensured SHALL get a stamp in `<team state dir>/labels/`, and a repo with a stamp younger than 24 hours SHALL be skipped without any `gh` call. The section SHALL have a wall-clock budget (default 5 seconds) covering repo enumeration and all repos, run in parallel batches; every `gh` call SHALL be bounded by the hook's gh timeout and by the budget left, and a repo not finished in the budget SHALL be reported as `labels not checked this run` and left unstamped, so the hook always finishes inside its SessionStart timeout and emits every other section. A failure to enumerate repos, to list labels or to create a label SHALL NOT write the stamp and SHALL add a line to a `labels` section of the context naming the repo and the label (or the enumeration), and the hook SHALL still emit the context and exit 0. The chief's Bash allowlist SHALL NOT change.

#### Scenario: Missing labels created
- **WHEN** a repo has only `ready`
- **THEN** the hook runs `gh label create` for `question`, `needs-human`, `claimed:eng` and `epic` and for no other label, and the context says nothing is wrong

#### Scenario: Existing label untouched
- **WHEN** a repo has all five labels, one with a different colour
- **THEN** no `gh label create` runs and no call carries `--force`

#### Scenario: Cache
- **WHEN** the hook runs twice within 24 hours
- **THEN** the second run makes no `gh label` call for a repo whose first run succeeded
- **WHEN** the stamp is older than 24 hours
- **THEN** the repo is checked again

#### Scenario: Slow gh
- **WHEN** every `gh label` call takes 3 seconds
- **THEN** the hook finishes in under 12 seconds, emits the config, board and verify sections, and reports the repos not finished as `labels not checked this run`

#### Scenario: Failure surfaces
- **WHEN** `gh label list` fails for a repo, or `gh label create` fails for a label
- **THEN** the context names the repo (and the label for a create), no stamp is written, and the hook exits 0 with valid session JSON

### Requirement: Chief does not ask by default
`claude/agents/chief.md` SHALL tell the chief that for an unclear target or acceptance it picks the most reasonable default from the repo's existing patterns, the owner's notes and `team-knowledge search`, lists each choice under an `## Assumptions` section of the issue body (part of the body template), files the issue, applies `ready`, and tells the owner the assumptions in one line. It SHALL tell the chief to ask first only when the target repo cannot be determined from the config, or the owner's `chief.md` says that class of issue needs them. The default SHALL apply only to issues the chief writes itself; an issue someone else wrote, a verify-skill issue, an escalated engineer question and anything `chief.md` reserves SHALL still need the owner. It SHALL keep: an issue written by someone else is never labelled `ready` without the owner, `ready` never goes on an `epic`, dependency order, engineer-question handling and the guard rules.

#### Scenario: Prompt content
- **WHEN** `chief.md` is read
- **THEN** it contains `## Assumptions`, no instruction to ask the owner one question at a time for an unclear target, and the rules about someone else's issue, epics and dependency order

### Requirement: Chief hook deadline
`claude/hooks/team-chief-context.sh` SHALL set one hook-wide deadline (default 11 seconds from its start, `TEAM_CHIEF_HOOK_DEADLINE`) that every `gh` call it makes goes through `team_gh_timed`: each call SHALL get the smaller of its own cap and the whole seconds left to the deadline, and a call with less than one second left SHALL not run and SHALL fail with the reason `time budget spent`. A section that runs out SHALL say so and every section already gathered SHALL still be emitted, so the hook finishes inside the 15 second SessionStart timeout. The labels section's own budget and the knowledge search-server check SHALL NOT extend past the hook deadline; a check with no time left SHALL print `search: <name> not checked this run (time budget spent)` without connecting.

#### Scenario: Slow wildcard owners
- **WHEN** `allow_repos` holds three wildcard owners and each repo listing takes 3 seconds
- **THEN** the hook finishes in under 14 seconds, emits `chief.md` and the board, and the context says `time budget spent`

#### Scenario: Everything slow
- **WHEN** every `gh` call takes 3 seconds
- **THEN** the hook finishes in under 14 seconds and still emits the config section, `chief.md` and the sections that finished
