## MODIFIED Requirements

### Requirement: Merged TODO flip
The `flip-todo-on-merge` PostToolUse hook SHALL tick open `TODO.md` lines only for a PR number named by its argument or by the `gh pr merge <N>` command in the hook JSON, and SHALL always exit 0 when it flips nothing. A line is ticked only when one of the PR's change IDs is its leading tag and is not followed by `follow-up`, `follow-ups` or `evidence`.

#### Scenario: No PR number
- **WHEN** the hook runs with no argument and the hook JSON is empty or holds no `gh pr merge <N>` command
- **THEN** no `TODO.md` line changes
- **AND** no merged-PR lookup is made

#### Scenario: Merge in another repo
- **WHEN** the merge command names `-R owner/name` or `--repo owner/name` and the cwd repo's `origin` is a different repo
- **THEN** no `TODO.md` line changes

#### Scenario: Merge in the cwd repo
- **WHEN** the merge command names the cwd repo with `-R`, or names no repo
- **THEN** open lines led by one of the PR's change IDs are ticked, except lines the PR itself added and `follow-up`, `follow-ups` and `evidence` lines
- **AND** every `gh` call for that PR carries the named repo
