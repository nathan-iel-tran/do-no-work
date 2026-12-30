## ADDED Requirements

### Requirement: Review round ledger
`land.sh check` SHALL count the BLOCK verdicts of the change in `$HOME/.claude/verdicts`, with or without `--verdict`, and SHALL read no other location. A non-PASS verdict file of the repository not named `<repo-name>-<pr>-<sha7>.md` SHALL make `check` refuse. A verdict file named `<repo-name>-<pr>-<sha7>.md` SHALL count as a BLOCK when its last `VERDICT:` line is `VERDICT: BLOCK`. The verdict file passed to `--verdict` SHALL NOT be counted. A verdict of another PR of the same repository SHALL belong to the same change as the checked PR when any of these holds: the lowercased id in the leading `[...]` of the PR titles is equal; the head branch names are equal; the leading `<letters>-<digits>` token of the head branch names, or of one branch and the other's title id, is equal; or the other PR was created before the checked PR and at most 14 days earlier, and the two PRs share more than half of the files of the PR with fewer files.

When 3 or more BLOCK verdicts belong to the change, `check` SHALL print `REFUSED: review cap reached (3 BLOCKs: <files>); owner go needed` and exit 1, unless the environment variable `LAND_CAP_OVERRIDE` equals the change id (the title id or the branch id prefix of the checked PR), an owner-only override that `land.sh` SHALL read from its environment only. When 1 or more BLOCK verdicts belong to the change, a verdict file passed to `--verdict` SHALL carry at least as many distinct-id lines `Prior: <id> fixed|open|disputed` as there are earlier BLOCK verdicts, else `check` SHALL refuse with the reason. The checks of head, scope and a PASS verdict SHALL be unchanged.

#### Scenario: Cap reached on the same PR
- **WHEN** the verdicts directory holds 3 BLOCK verdicts of PR 7 and `check` runs on PR 7 with a full-scope PASS verdict
- **THEN** the output is `REFUSED: review cap reached (3 BLOCKs: ...); owner go needed` and the exit code is 1

#### Scenario: Cap carried to a new PR
- **WHEN** the 3 BLOCK verdicts belong to PR 7 and `check` runs on PR 9 with the same title id, the same branch, or more than half of PR 7's files within 14 days
- **THEN** the same refusal applies

#### Scenario: Owner override
- **WHEN** `LAND_CAP_OVERRIDE` is set to the change id in the environment of the check
- **THEN** the cap does not refuse

#### Scenario: Later round without Prior lines
- **WHEN** the change has 1 earlier BLOCK and the verdict has no `Prior:` line
- **THEN** `check` refuses with the reason

#### Scenario: Malformed verdict fails closed
- **WHEN** a verdict file of the same change has no `VERDICT: PASS` or `VERDICT: BLOCK` as its last `VERDICT:` line
- **THEN** `check` prints `REFUSED: cannot parse the verdict in <file>` and exits 1

#### Scenario: First round and PASS history unaffected
- **WHEN** the change has no BLOCK verdict
- **THEN** the ledger changes nothing
