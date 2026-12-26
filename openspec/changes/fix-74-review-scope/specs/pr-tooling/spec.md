## ADDED Requirements

### Requirement: Review scope on reviewer verdicts
The `reviewer` agent card SHALL end every report with the three lines `Review scope: full` or `Review scope: delta since <full sha>`, then `Reviewed head: <full sha>`, then `VERDICT: PASS` or `VERDICT: BLOCK`. The scope SHALL be `full` for a first review or when the prompt carries no Re-review inputs, and `delta since <full sha>` when the card's Re-review section applies. `claude/skills/land/land.sh check --verdict` and `bin/review-pass` SHALL refuse a verdict file whose last `Review scope:` line is missing or is not exactly `Review scope: full`, in addition to their existing head and verdict checks, and `review-pass` SHALL post nothing when it refuses. The `land` skill SHALL run a round after a BLOCK as a delta re-review, whose PASS clears that round only, and SHALL take the merge verdict from a fresh full-diff review of the final head.

#### Scenario: Delta verdict on the current head
- **WHEN** the verdict file says `Review scope: delta since <sha>`, `Reviewed head:` the current head and `VERDICT: PASS`
- **THEN** `land.sh check` ends with `REFUSED:` naming the scope and `review-pass` exits 1 posting nothing

#### Scenario: Verdict without a scope line
- **WHEN** the verdict file has a matching head and `VERDICT: PASS` but no `Review scope:` line
- **THEN** both refuse

#### Scenario: Full verdict
- **WHEN** the verdict file says `Review scope: full`, the current head and `VERDICT: PASS`
- **THEN** `land.sh check` ends with `READY <sha>` and `review-pass` posts the status
