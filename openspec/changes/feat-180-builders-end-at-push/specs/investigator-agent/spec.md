## ADDED Requirements

### Requirement: Investigator watches CI for its batch
After builders hand back `CI: pending`, the investigator SHALL run `pr-wait-settled` once for the whole batch in the foreground with a 270 s timeout under a Bash `timeout` of 300000 (a subagent's prompt cache lasts 5 minutes), calling it again on `pending`. A red PR SHALL get a fresh foreground `implementer` on the same worktree with the PR, its head, the red check names and the PR's BLOCK count so far, at most 3 fix runs per PR; after the third the PR is reported red as it stands. The investigator SHALL keep that count per PR, adding the BLOCK verdicts each hand-back's `Review` line shows. When the watcher exits 2 the investigator SHALL NOT run it again and SHALL report those PRs as unwatched with its stderr line. The `needs review` flow is unchanged.

#### Scenario: Red PR
- **WHEN** the watcher reports `red:` for a PR
- **THEN** the investigator spawns a fresh foreground `implementer` fix run on that worktree, up to 3 per PR

#### Scenario: Still pending
- **WHEN** the watcher exits 1 with `pending:`
- **THEN** the investigator runs it again

## MODIFIED Requirements

### Requirement: Collect and hand back once
The investigator SHALL read each hand-back. For a builder that hands back `needs review` it SHALL run a `reviewer` on its diff file. Because it cannot message a finished builder or push for it, after the reviewer's verdict it SHALL spawn a fresh foreground `implementer` on the same worktree, carrying the PASS and the reviewer's agent ID or the findings verbatim; when a follow-up builder hands back `needs review` again it SHALL run another reviewer and spawn another fresh builder, up to 3 review rounds per PR, the cap limits findings only: a PASS at the cap SHALL still go to a fresh builder to push, while findings or a further `needs review` at the cap SHALL spawn nothing more and the unpushed or unreviewed head SHALL be listed in the PRs table. It SHALL NOT fix a builder's PR itself: a red PR goes to a fresh `implementer` fix run as the requirement "Investigator watches CI for its batch" says, and a PR still red after the third fix run, or blocked, SHALL be reported as it stands. With no Agent tool or a refused spawn it SHALL spawn nothing and instead list each ranked fix as a ready brief in the findings table. It SHALL remove any read-only worktree it made with `safe-worktree-remove <path>`, name any it could not remove, and hand back once as tables: findings (finding, evidence, saving, PR or `next`), PRs (link, before -> after, CI, review verdict and head) and owner decisions ranked by saving.

It SHALL NOT edit, commit or push in any checkout, label or merge a PR, spawn any agent type but `implementer` and `reviewer`, or change settings.

#### Scenario: Builder PR is red
- **WHEN** a builder's PR is red
- **THEN** the investigator spawns a fresh foreground `implementer` fix run, up to 3 per PR, and does not fix it itself

#### Scenario: Builder PR is blocked
- **WHEN** a builder's PR is blocked on the review cap or on the owner
- **THEN** the investigator lists it as it stands

#### Scenario: Builder hands back needs review
- **WHEN** a builder hands back `needs review` and the reviewer ends `VERDICT: PASS`
- **THEN** the investigator spawns a fresh foreground `implementer` on that worktree with the PASS and the reviewer's agent ID, and does not push itself

#### Scenario: Follow-up builder hands back needs review again
- **WHEN** a follow-up builder hands back `needs review` a second time
- **THEN** the investigator runs another reviewer on the new diff and spawns another fresh foreground `implementer` with the verdict, up to 3 review rounds per PR

#### Scenario: Review cap reached
- **WHEN** a PR has used 3 review rounds and the latest round has findings, or the builder hands back `needs review` again
- **THEN** the investigator spawns nothing more and lists the unpushed or unreviewed head in the PRs table as it stands

#### Scenario: PASS at the cap
- **WHEN** the third review round ends `VERDICT: PASS`
- **THEN** the investigator still spawns a fresh foreground `implementer` on that worktree to push

#### Scenario: No Agent tool
- **WHEN** the Agent tool is missing or a spawn is refused
- **THEN** the investigator edits nothing and lists each fix as a ready brief in the findings table

#### Scenario: Label or merge
- **WHEN** a builder's PR is green and reviewed
- **THEN** the investigator neither labels nor merges it and leaves that to the parent
