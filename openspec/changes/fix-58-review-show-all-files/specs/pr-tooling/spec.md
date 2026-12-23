## ADDED Requirements

### Requirement: Review changed-file checklist
`scripts/claude-review-inputs.sh` SHALL also write `changed-files.txt` in its output directory: the paths changed in `BASE_REV...HEAD_SHA` without rename detection, one per line, wrapped in the same per-run fence as the other input files. The first-pass prompt of `.github/workflows/claude-review.yml` SHALL name that file as the list of files to review, SHALL state that documentation, specifications, changelog fragments and other prose files are part of the review and are checked against the code they describe, and SHALL require every listed file to be shown with `claude-review-show.sh diff` before the model answers. Coverage SHALL stay strict: no file class is exempt from being shown because it is prose, and a changed file the model did not show SHALL still count as `unseen`.

#### Scenario: Checklist matches the diff
- **WHEN** a pull request changes code, a docs file and a changelog fragment
- **THEN** `changed-files.txt` lists all three paths between the fence lines, and a deleted or renamed file appears as its old and new paths

#### Scenario: Prose file not shown
- **WHEN** the model shows every code file but not a changed docs file
- **THEN** the ledger marks the docs file `unseen` and the outcome is `needs-human`

#### Scenario: Prompt requires every file
- **WHEN** the first-pass prompt is read
- **THEN** it names `changed-files.txt`, includes docs, specs and changelog fragments in the review, and requires each listed file shown before the answer
