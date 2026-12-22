## ADDED Requirements

### Requirement: Engineer checks its PR size
The default engineer allowlist in `bin/team-dispatch` SHALL contain `Bash(pr-size:*)`. The run prompt of every role (the checks section `team-dispatch` appends to the role prompt, whether or not the repo declares checks) SHALL tell the engineer to run `pr-size local` before it opens the PR, and when it exits 1 not to open the PR but to write a `question` that proposes a split into PRs under the limit and names the piece this issue covers, and never to add the override label or edit `.github/pr-size.conf` to get under the limit.

#### Scenario: Allowlist
- **WHEN** a run starts with `eng_allowed_tools` empty
- **THEN** the `--allowedTools` argument holds `Bash(pr-size:*)`

#### Scenario: Prompt with declared checks
- **WHEN** a run starts for a repo whose `.claude/team.json` declares checks
- **THEN** the prompt lists the checks and tells the engineer to run `pr-size local` before opening the PR

#### Scenario: Prompt without declared checks
- **WHEN** a run starts for a repo with no `.claude/team.json`
- **THEN** the prompt still tells the engineer to run `pr-size local` before opening the PR
