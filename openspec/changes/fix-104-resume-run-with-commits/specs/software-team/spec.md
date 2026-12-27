## ADDED Requirements

### Requirement: Resume a run that left work
When `team-dispatch` claims an issue whose run record has `status` `failed` or `blocked` and whose worktree exists, it SHALL check that worktree's git config as for any resumed worktree and keep it, without calling `safe-worktree-remove`, when it has commits beyond the default branch head it fetched or uncommitted or untracked files. It SHALL then start the engineer in that worktree with fixed prompt text that says an earlier run left its commits and files there and to continue from them. A worktree with neither, a worktree that cannot be inspected, and a record with any other status SHALL be removed through `safe-worktree-remove` and get a fresh run, as before.

#### Scenario: Failed run left commits
- **WHEN** the record is `failed`, the worktree has a commit beyond the default branch head, and `ready` is labelled again
- **THEN** the engineer starts in the same worktree, the commit is still there, `safe-worktree-remove` is not called and the prompt says the worktree holds earlier work

#### Scenario: Blocked run left dirty files
- **WHEN** the record is `blocked` and the worktree has an uncommitted file
- **THEN** the file is kept and the engineer starts in the same worktree

#### Scenario: Clean worktree
- **WHEN** the record is `failed` and the worktree has no commits beyond the default branch head and no changes
- **THEN** the worktree goes through `safe-worktree-remove` and a fresh worktree is used
