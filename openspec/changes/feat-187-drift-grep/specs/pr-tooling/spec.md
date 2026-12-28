## ADDED Requirements

### Requirement: Stale literals listed from a diff
`bin/drift-grep [--strict] [base]` SHALL diff the working tree against the merge base of `base` (default `origin/main`) and HEAD, and collect the literals the diff removes from code files. Code files are every tracked file except `*.md`, `docs/`, `openspec/`, `CHANGELOG.md`, `changelog.d/` and lock files. The literal classes are: a number with a unit (`60s`, `5 minutes`, `100 ms`, `10MB`, `80%`, `3 retries`), a bare number of two or more digits on a line the diff replaces (a removed number absent from the added lines of the same hunk), a `NAME=value`, `NAME: value` or `NAME:-value` assignment of a number with a name of three or more characters, a `--flag` of five or more characters, an ENV_NAME (upper case with an underscore, or `$NAME` of four or more characters), and a path (two or more segments with a file extension or a top-level directory of the repo), including the path of every deleted code file. It SHALL drop a literal that the diff adds back in a code file, and one that still stands in code. A bare number counts as still standing in code only when it stands in the file it was removed from; every other literal counts when it stands in any code file. It SHALL then search `*.md`, `docs/` and `openspec/` (specs, pending changes and `config.yaml`), excluding `CHANGELOG.md`, `changelog.d/`, `openspec/changes/archive/` and files the diff adds, and print each remaining literal with the file it was removed from and up to five doc hits as `file:line: text` (each cut to 160 characters, then a line saying how many more). Matching SHALL respect word boundaries: `--foo` does not match `--foo-bar`, `JOBS=6` does not match `JOBS=60`, and a unit literal matches the same number with any alias of that unit (`60s`, `60 seconds`). A bare number matches a doc line only when a unit alias follows it (`60 seconds`, `60s`), never a number standing alone. It SHALL exit 0 whatever it finds; with `--strict` it SHALL exit 1 when it prints a literal. A bad argument, a directory that is not a git repository or a base that does not resolve SHALL exit 2 with a message on stderr.

#### Scenario: A removed interval still in a live spec
- **WHEN** the diff changes `<integer>60</integer>` to `<integer>120</integer>` in a plist and `openspec/specs/x/spec.md` says "every 60 seconds"
- **THEN** the output lists `60` with `openspec/specs/x/spec.md:<line>` and the exit status is 0

#### Scenario: A changed assignment in a pending delta
- **WHEN** the diff changes `JOBS=6` to `JOBS=8` and a pending `openspec/changes/*/specs/*/spec.md` says `JOBS=6`
- **THEN** the output lists `JOBS=6` with that file and line, and does not list a line that says `JOBS=60`

#### Scenario: A deleted workflow named in a proposal
- **WHEN** the diff deletes `.github/workflows/old.yml` and a pending `proposal.md` mentions `.github/workflows/old.yml`
- **THEN** the output lists the path with that proposal line

#### Scenario: A literal still used in code
- **WHEN** the diff removes `--verbose` from one script and another code file still contains `--verbose`, or the diff adds it back
- **THEN** the output does not list `--verbose`, whatever the docs say

#### Scenario: A bare number needs a unit in the doc
- **WHEN** the diff changes `sleep 45` to `sleep 90` and a doc says "Count 45 items" but not "45 seconds"
- **THEN** the output does not list `45`; if the doc says "Wait 45 seconds" it lists that line

#### Scenario: Strict
- **WHEN** it lists a literal and `--strict` is given
- **THEN** it exits 1; without `--strict` it exits 0

#### Scenario: Nothing stale
- **WHEN** no removed literal appears in the docs
- **THEN** it prints `drift-grep: no stale literals` and exits 0
