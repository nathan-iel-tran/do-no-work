## MODIFIED Requirements

### Requirement: Fragment format
A fragment SHALL be `changelog.d/<type>-<N>.md` where `<type>` is one of `feat`, `fix`, `docs` or `chore` and `<N>` is a whole number. It SHALL hold exactly one non-empty line, the description without the change ID. `changelog.d/README.md` SHALL be ignored. The script SHALL run from the root of the git repo that holds the current directory. When the current directory is not in a git repo, the script SHALL run from it only if it holds `changelog.d/` or `CHANGELOG.md`; otherwise `next`, `check` and `compile` SHALL print a reason to stderr, print nothing to stdout and exit 1.

#### Scenario: Valid fragment
- **WHEN** `changelog.d/feat-5.md` holds `add a thing`
- **THEN** `scripts/changelog.sh check` accepts it

#### Scenario: Directory with no changelog outside a repo
- **WHEN** the current directory is not in a git repo and holds neither `changelog.d/` nor `CHANGELOG.md`
- **THEN** `scripts/changelog.sh next fix` prints a reason to stderr, nothing to stdout, and exits 1
