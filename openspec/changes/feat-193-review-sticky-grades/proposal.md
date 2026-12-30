## Why
- feat-193: PR #303 itself took four full reviews on the card text, and the review loops it was built to shrink repeat on every PR: a later reviewer raises a finding an earlier round graded low, regrades it as medium on unchanged code, or finds a class instance outside the diff only in round 3, so the cap goes on discovery and not on fixes.
- Review rounds carry no grades between them: the final-head reviewer sees findings but not Notes or the declared Open list, so it cannot tell a known low from a new find.
- The cards and `land` skill now carry the fix; the OpenSpec deltas from chore-230 and feat-65 still say the opposite in four places, so a spec-based review would flag the cards as the bug.

## What Changes
- `reviewer` card: a `## Sticky grades` section. Every later review gets all earlier findings, Notes and the declared Open list. A finding keeps its grade while the code under it is unchanged: no re-raising a low item, no move to a higher grade. The Open list is context and never excuses new or changed code with no test. A late finding on code an earlier full review read says why it was missed and is at most medium unless it is a real defect. A BLOCK report holds findings only. The finding-class sweep Greps the whole repo, docs and diagrams outside the diff included.
- `implementer` card: lists only the branches it declares untested (rows, or the single line `none`) under `## Proof`, in the reviewer prompt and in `Open`; from round 2 it fixes only the findings; it saves reviewer reports byte-for-byte; the `Prior findings` file holds findings, Notes and the declared Open list.
- `land` skill: the final-head reviewer gets the Notes of every earlier verdict and the declared Open list inside `Prior findings`, as read-only inputs; the scope stays `full`.

## Resolves
The deltas on this change restate requirements that disagree with the cards:
- chore-230 `reviewer-agent` "Scope-locked later rounds": `Prior findings` held findings only, with no Notes, Open list or grade rule.
- chore-230 `reviewer-agent`: no cap of "at most medium unless a real defect" on a late finding.
- chore-230 `implementer-agent` "Self-review against the reviewer checklist": a class is fixed "across the diff"; the reviewer now sweeps outside the diff.
- No spec had round-2-on fix scope or the Open-only declared-untested list: added here.

They archive after chore-230 and feat-65.

## Non-goals
- No change to `review-pass`, `land.sh` or the CI `claude-review` check.
- `autobuild` and `floor` skills pass only `Prior findings` to later reviewers; wiring them for Notes and the Open list is left open.

## Impact
`claude/agents/reviewer.md`, `claude/agents/implementer.md`, `claude/skills/land/SKILL.md`, `docs/skills.md`, `tests/reviewer_agent_test.sh`, `tests/implementer_agent_test.sh`, `tests/land_test.sh`, `changelog.d/feat-193.md`.
