## MODIFIED Requirements

### Requirement: Flip TODO on merge
`flip-todo-on-merge.sh` SHALL take the PR number from its argument, else from `gh pr merge <N>` in hook stdin JSON; with neither it flips nothing and exits 0. It SHALL derive change IDs from `[id-N]` in the PR title and the leading `id-N` of the branch, falling back to bare IDs in the title. It SHALL change `- [ ]` to `- [x]` on open lines of the repository root `TODO.md` whose first token after the checkbox is one of those IDs, as a whole token, SHALL NOT commit, and SHALL write nothing under `--dry-run`.

It SHALL NOT change a line that carries the ID only later in its text. It SHALL NOT change a line whose leading ID is followed by `follow-up`, `follow-ups` or `evidence` (case-insensitive, with optional `:` or `,` between), because such lines record work the merged PR did not do.

It SHALL NOT tick a line the merged PR itself added. The added lines are the lines starting `+- [ ]` in the `TODO.md` section of `gh pr diff <N>`, and a line is treated as added when its text after the checkbox equals an added line.

When `gh pr diff` fails, it SHALL tick nothing, log the reason and exit 0.

#### Scenario: Follow-up added by the PR
- **WHEN** the PR diff adds `- [ ] feat-169 apply on host` to `TODO.md` and the PR is `[feat-169]`
- **THEN** that line stays open

#### Scenario: Pre-existing line
- **WHEN** an open `TODO.md` line led by `feat-169` is not in the PR's added lines
- **THEN** it becomes `- [x]`

#### Scenario: Diff unavailable
- **WHEN** `gh pr diff` exits non-zero
- **THEN** `TODO.md` is unchanged, a log line gives the reason and the exit status is 0

#### Scenario: No PR number
- **WHEN** the script runs with no argument and the hook JSON holds no `gh pr merge <N>` command
- **THEN** `TODO.md` is unchanged, no `gh` call is made and the exit status is 0

#### Scenario: Follow-up and evidence lines
- **WHEN** the PR is `[feat-48]` and `TODO.md` has open lines `feat-48 follow-up: x`, `feat-48 follow-ups (out of scope): z` and `feat-48 evidence: y`
- **THEN** all three stay open

#### Scenario: Real line beside follow-ups
- **WHEN** the same `TODO.md` also has an open line `feat-48 thing`
- **THEN** only `feat-48 thing` becomes `- [x]`

#### Scenario: ID mentioned later in the line
- **WHEN** an open line reads `claude-review (feat-48 follow-up): y` and the PR is `[feat-48]`
- **THEN** the line stays open
