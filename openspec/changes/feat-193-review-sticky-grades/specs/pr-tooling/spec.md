## MODIFIED Requirements

### Requirement: Review scope on reviewer verdicts
The `reviewer` agent card SHALL end every report with the three lines `Review scope: full` or `Review scope: delta since <full sha>`, then `Reviewed head: <full sha>`, then `VERDICT: PASS` or `VERDICT: BLOCK`. The scope SHALL be `delta since <full sha of the last reviewed head>` only when the prompt gives a delta file and a last reviewed head as a re-review, and `full` otherwise: for a first review, for a prompt with no last reviewed head, and for a final-head review even when it carries `Prior findings`, `Last reviewed head`, the Notes of earlier verdicts and the declared Open list as context. `claude/skills/land/land.sh check --verdict` and `bin/review-pass` SHALL refuse a verdict file whose last `Review scope:` line is missing or is not exactly `Review scope: full`, in addition to their existing head and verdict checks, and `review-pass` SHALL post nothing when it refuses. The `land` skill SHALL run a round after a BLOCK as a delta re-review, whose PASS clears that round only, and SHALL take the merge verdict from a fresh full-diff review of the final head. It SHALL give that reviewer the Notes of every earlier verdict and the declared Open list in the same `Prior findings` field as the findings, as read-only inputs and not Re-review inputs, and tell it that a finding keeps its grade while the code under it is unchanged and that the Open list never excuses untested new or changed code.

#### Scenario: Delta verdict on the current head
- **WHEN** the verdict file says `Review scope: delta since <sha>`, `Reviewed head:` the current head and `VERDICT: PASS`
- **THEN** `land.sh check` ends with `REFUSED:` naming the scope and `review-pass` exits 1 posting nothing

#### Scenario: Verdict without a scope line
- **WHEN** the verdict file has a matching head and `VERDICT: PASS` but no `Review scope:` line
- **THEN** both refuse

#### Scenario: Full verdict
- **WHEN** the verdict file says `Review scope: full`, the current head and `VERDICT: PASS`
- **THEN** `land.sh check` ends with `READY <sha>` and `review-pass` posts the status

#### Scenario: Final-head review carrying prior findings
- **WHEN** the final-head review prompt carries `Prior findings` and `Last reviewed head: <sha>` but no delta file
- **THEN** the verdict ends `Review scope: full`

#### Scenario: Final-head review carrying prior grades
- **WHEN** the `land` skill briefs the final-head reviewer on a PR whose earlier rounds left Notes and a declared Open list
- **THEN** the prompt carries the Notes and the Open list inside `Prior findings`, with no delta file, and the verdict ends `Review scope: full`
