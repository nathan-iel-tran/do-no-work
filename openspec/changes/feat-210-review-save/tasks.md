## 1. Proof
- [x] 1.1 A PreToolUse hook on SubagentHandback in an installed user-level agent card fires (tested with a throwaway HOME; a project-level card in an untrusted folder did not fire)

## 2. Hook and save command (before #349)
- [x] 2.1 Failing tests: `tests/review_handback_test.sh`, `tests/review_save_test.sh`
- [x] 2.2 `claude/hooks/review-handback.sh` and the `--check-report` mode of `bin/review-save`
- [x] 2.3 `bin/review-save <owner/repo> <pr>`
- [x] 2.4 Reviewer card frontmatter wires the hook; docs: hooks.md, scripts.md, REFERENCE.md

## 3. Gates (#349 is parked and is rebased onto this; #352 is open and also edits land.sh)
- [x] 3.1 Failing tests: land names, review-pass transcript check, team-lander and gate-self-merge description
- [x] 3.2 `land.sh`, `bin/review-pass`, `bin/team-lander`, `gate-self-merge.sh` in one change
- [x] 3.3 Land skill, `post-pr-create.sh`, implementer and investigator cards run `review-save`
