## ADDED Requirements

### Requirement: Reviewer hand-back format check
A PreToolUse hook on `SubagentHandback`, declared in the `reviewer` card frontmatter, SHALL act only on a hand-back whose `agent_type` is `reviewer`. It SHALL refuse the report (exit 2 and the reason on stderr) unless its last line is exactly `VERDICT: PASS` or `VERDICT: BLOCK`; when the reviewer's prompt holds a 40-character sha or cannot be read, the line before it is exactly `Reviewed head: <40 hex>` and the line before that is `Review scope: full` or `Review scope: delta since <40 hex>`; a delta report has a line `Reviewer model: <id>` just before the scope line; and every line that starts with `Prior:` is `Prior: <id> fixed|open|disputed`. The reason SHALL show the line to write. After 2 refusals of one reviewer run it SHALL let the report through. A hook input it cannot parse, a missing tool or any other failure SHALL let the report through. It SHALL NOT refuse any other agent type or tool.

#### Scenario: Good report
- **WHEN** a reviewer hands back a report ending `Review scope: full`, `Reviewed head: <sha>`, `VERDICT: PASS`
- **THEN** the hook exits 0

#### Scenario: Malformed lines
- **WHEN** a report lacks the verdict line, has an abbreviated head, has a delta scope with no `Reviewer model:` line, or holds `Prior: 3 maybe`
- **THEN** the hook exits 2 and the reason names the line to write

#### Scenario: Third hand-back passes
- **WHEN** the same reviewer run hands back a malformed report a third time
- **THEN** the hook exits 0

#### Scenario: Other agents and a crash
- **WHEN** the agent type is not `reviewer`, or the input is not JSON
- **THEN** the hook exits 0

### Requirement: Review save from the reviewer's transcript
`review-save <owner/repo> <pr>` SHALL find reviewer transcripts in `$REVIEW_SAVE_PROJECTS` (default `$HOME/.claude/projects`): a subagent transcript whose `.meta.json` has `agentType` `reviewer`, and a headless session whose first record is `agent-setting` `reviewer`. From each it SHALL take every delivered report (a `SubagentHandback` call whose result is not an error; for a headless session the last assistant text), and save the reports whose last line is `VERDICT: PASS` or `VERDICT: BLOCK`, whose last `Reviewed head:` line names a commit of the PR, and whose `Reviewer model:` line, when present, names a model the transcript used. It SHALL write each report byte for byte to `$REVIEW_SAVE_VERDICTS` (default `$HOME/.claude/verdicts`) as `<repo-name>-<pr>-<sha7>-<agent-id>.md`, where the id is the subagent id or the headless session id; when one run delivered two reports for one head, the last is saved. It SHALL NOT overwrite a file, SHALL NOT save a report already held word for word in any `<repo-name>-<pr>-<sha7>*.md` file, SHALL print each file it wrote or skipped with the reason, and SHALL exit 1 with a message when a transcript of a reviewer has no user or assistant record (an unknown format; a transcript with a user record and no assistant record yet is skipped with a message, and a half-written last line is ignored), when a report of the same name differs from the saved file, or when it finds no report of the PR (a report counts as found when it is saved or already saved).

#### Scenario: Builder-started and main-started reviewers
- **WHEN** both kinds of transcript hold a delivered report on a head of the PR
- **THEN** each is written under its own agent id

#### Scenario: Two reviews of one head
- **WHEN** two reviewers reported on the same head
- **THEN** two files exist, one per agent id

#### Scenario: Refused then fixed
- **WHEN** the transcript holds a refused hand-back and a delivered one
- **THEN** only the delivered report is saved

#### Scenario: Wrong agent type, foreign head or model mismatch
- **WHEN** the transcript is not a reviewer's, the head is not a commit of the PR, or the model line names a model the transcript did not use
- **THEN** nothing is saved for it and the reason is printed

#### Scenario: Second run
- **WHEN** `review-save` runs again with no new transcript
- **THEN** no file changes and no report is saved twice

#### Scenario: Unknown format
- **WHEN** a reviewer transcript holds no user or assistant record
- **THEN** the exit code is 1 and the message says the format is unknown

### Requirement: Verdict file names
A verdict file SHALL be named `<repo-name>-<pr>-<sha7>.md`, `<repo-name>-<pr>-<sha7>-delta.md` or `<repo-name>-<pr>-<sha7>-<agent-id>.md`. This requirement replaces the file-name rule of `Review round ledger` (change feat-194-land-round-ledger): `land.sh check` SHALL accept all three forms, and a report saved under two names SHALL count once.

#### Scenario: Agent-id name accepted
- **WHEN** the verdicts directory holds a BLOCK file named `<repo-name>-<pr>-<sha7>-<agent-id>.md`
- **THEN** `check` counts it as a BLOCK of the change and does not refuse on its name

#### Scenario: Same report saved twice
- **WHEN** the same report text exists under the old name and the agent-id name
- **THEN** it counts once

### Requirement: Review pass checks the transcript
`review-pass` SHALL run `review-save --verify <reviewer agent id> <verdict files>` and post nothing, exiting 1, unless every verdict file is a report that a reviewer transcript delivered (trailing newlines aside) and the last one was delivered by the reviewer named by the id; a missing transcript is a refusal. It SHALL post the status description `independent reviewer PASS on <first 12 characters of sha> by <reviewer id> report <first 16 hex characters of the sha256 of the last verdict file's text, trailing newlines removed>` and the same `report` hash on the first line of the PR comment. This replaces the status description of `Review pass binds the reviewer and the head` (change fix-63-merge-guards), narrows `Head-bound independent review status` (change feat-59-sha-bound-review), whose status carries only a short description, and narrows `Review chain in review-pass` (change feat-196-review-chain), which now also requires each link to be a delivered report. `gate-self-merge.sh` and `team-lander` SHALL accept the description with or without the ` report <16 hex>` ending (a status posted before this change keeps working) and SHALL refuse one whose ending is not exactly 16 lowercase hex characters. This replaces the description text matched by `REVIEWED must come from CI or be backed by a review of the head` (change fix-63-merge-guards) and `Head-bound evidence only` (change feat-190-lander).

#### Scenario: Altered byte
- **WHEN** the verdict file differs from the transcript report by one byte
- **THEN** `review-pass` posts nothing and exits 1

#### Scenario: Missing transcript or another reviewer
- **WHEN** no transcript holds the reviewer id, or the id names a reviewer that did not deliver the last file
- **THEN** `review-pass` posts nothing and exits 1

#### Scenario: Gates read the new description
- **WHEN** the status description ends ` report <16 hex>`, or has no such ending
- **THEN** both gates accept it, and refuse one whose hash is shorter, longer or not hex

### Requirement: Builders save reviews with review-save
The land skill, the `post-pr-create` hook text and the implementer and investigator cards SHALL tell the builder to run `review-save <owner/repo> <pr>` after `gh pr create` and after each later review, and never to retype a report into `~/.claude/verdicts`. This replaces the instruction to save a report by hand to `<repo-name>-<pr>-<sha7>.md` in the land skill and the `post-pr-create` text of `Review path hint after PR creation` (changes docs-12-fleet-merge-grant, fix-63-merge-guards, fix-145-ci-wait-cap). `land.sh check --verdict` keeps its rules of `Head-bound reviewer verdict` (changes feat-69-land-skill, feat-183-land-tiers) and `Review chain verdict` (change feat-196-review-chain): the file it is given need not be in the verdicts directory.

#### Scenario: Card text
- **WHEN** the land skill, the hook text and the builder cards are read
- **THEN** each names `review-save` and none says to write a verdict file by hand
