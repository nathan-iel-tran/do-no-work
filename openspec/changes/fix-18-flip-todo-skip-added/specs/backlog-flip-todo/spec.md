## ADDED Requirements

### Requirement: Flip TODO on merge
`flip-todo-on-merge.sh` SHALL take the PR number from its argument, else from `gh pr merge <N>` in hook stdin JSON, else from the most recently merged PR. It SHALL derive change IDs from `[id-N]` in the PR title and the leading `id-N` of the branch, falling back to bare IDs in the title. It SHALL change `- [ ]` to `- [x]` on open lines of the repository root `TODO.md` that contain one of those IDs as a whole token, SHALL NOT commit, and SHALL write nothing under `--dry-run`.

It SHALL NOT tick a line the merged PR itself added. The added lines are the lines starting `+- [ ]` in the `TODO.md` section of `gh pr diff <N>`, and a line is treated as added when its text after the checkbox equals an added line.

When `gh pr diff` fails, it SHALL tick nothing, log the reason and exit 0.

#### Scenario: Follow-up added by the PR
- **WHEN** the PR diff adds `- [ ] feat-169 apply on host` to `TODO.md` and the PR is `[feat-169]`
- **THEN** that line stays open

#### Scenario: Pre-existing line
- **WHEN** an open `TODO.md` line carrying `feat-169` is not in the PR's added lines
- **THEN** it becomes `- [x]`

#### Scenario: Diff unavailable
- **WHEN** `gh pr diff` exits non-zero
- **THEN** `TODO.md` is unchanged, a log line gives the reason and the exit status is 0
