## ADDED Requirements

### Requirement: PR size check
`bin/pr-size event <payload>` SHALL read the PR number and repository from the GitHub event payload, then the PR's labels and `changed_files` from `gh api repos/<repo>/pulls/<n>` and its files from `gh api --paginate repos/<repo>/pulls/<n>/files`, and SHALL count `additions + deletions` over every file except `changelog.d/*`, `openspec/changes/*` and the `exclude` globs of `.github/pr-size.conf` read from the contents API at the PR's `base.sha`, never from the PR's own checkout (absent at the base means the defaults). It SHALL print the count, the limit and the number of excluded lines, and exit 1 when the count exceeds the limit (`limit` in the config, default 500) and the PR does not carry the override label (`label` in the config, default `large-pr`). On exit 1 it SHALL print how to split the PR and how to override. With the override label it SHALL print that the label overrides and exit 0. It SHALL exit 2, without a verdict, when the payload, the API or the config cannot be read, when the file list is shorter than `changed_files`, when the config cannot be read for any reason but a 404, when the config has an unknown key, or when its `label` is one automation sets (`REVIEWED`, `needs-human`, `ready`, `claimed:eng`, `question`, `epic`, `role:*`, any case). `.github/workflows/pr-size.yml` SHALL run it as job `pr-size` on `ubuntu-latest` for `opened`, `synchronize`, `reopened`, `labeled` and `unlabeled` pull request events.

#### Scenario: Within the limit
- **WHEN** a PR changes 300 lines in counted files
- **THEN** `pr-size` prints `300 changed lines` and the limit, and exits 0

#### Scenario: Over the limit
- **WHEN** a PR changes 501 lines in counted files and has no `large-pr` label
- **THEN** `pr-size` prints the count, the limit and the override hint, and exits 1

#### Scenario: Excluded files do not count
- **WHEN** a PR changes 100 counted lines, 900 lines under `changelog.d/` and `openspec/changes/`, and 400 lines in a file matching an `exclude` glob
- **THEN** `pr-size` counts 100 lines and exits 0

#### Scenario: Override label
- **WHEN** a PR changes 900 counted lines and carries `large-pr`
- **THEN** `pr-size` prints the count and that the label overrides, and exits 0

#### Scenario: Label read at run time
- **WHEN** the event payload lists no labels but the API lists `large-pr`
- **THEN** the override applies

#### Scenario: PR edits its own config
- **WHEN** a PR changing 900 counted lines also adds `exclude *`, or `limit 99999`, or `label REVIEWED`, and carries `REVIEWED`
- **THEN** the base config applies, `pr-size` counts 900 lines and exits 1

#### Scenario: Reserved override label
- **WHEN** the base config sets `label REVIEWED`
- **THEN** `pr-size` exits 2 and says the label is reserved

#### Scenario: Non-ASCII path
- **WHEN** a PR changes 700 lines in `changelog.d/café.md` and 100 elsewhere
- **THEN** `pr-size` counts 100 lines, in `event` and in `local` mode alike

#### Scenario: Paginated file list
- **WHEN** the files endpoint answers in two pages
- **THEN** the lines of both pages are counted

#### Scenario: Incomplete file list
- **WHEN** the API lists 2 files and reports `changed_files` of 5
- **THEN** `pr-size` exits 2 and prints that it cannot count the PR

#### Scenario: API failure
- **WHEN** `gh api` exits non-zero
- **THEN** `pr-size` exits 2 with the reason and no verdict

### Requirement: Local PR size
`bin/pr-size local [BASE]` SHALL count `git diff --numstat -z BASE...HEAD` with the same exclusions, limit and exit codes as `event`, ignoring labels, reading `.github/pr-size.conf` as it is at `BASE`. `BASE` SHALL default to the `origin/HEAD` ref and the command SHALL exit 2 when it names no ref.

#### Scenario: Branch over the limit
- **WHEN** a branch adds 600 counted lines over `main`
- **THEN** `pr-size local main` prints 600 and exits 1

#### Scenario: Branch edits the config
- **WHEN** a branch adds `exclude *` to `.github/pr-size.conf` and `BASE` has `limit 100`
- **THEN** `pr-size local` still applies `limit 100`

#### Scenario: Renamed file
- **WHEN** a branch renames a 300-line file without changing it
- **THEN** it counts 0 lines
