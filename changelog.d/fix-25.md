claude-review recreates .claude-review-input before saving the PR body, so a symlink committed at that path cannot redirect the write to a file outside the workspace
