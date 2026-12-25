## 1. Tests first

- [x] 1.1 `tests/pr_proof_test.sh`: suite lines, pytest, jest, run-all table, no counts, exit status, `--file`, `--sha`, dirty tree, fence longer than the output's, truncation, footer holds the summary
- [x] 1.2 `tests/implementer_agent_test.sh` and `tests/team_eng_prompt_test.sh`: the cards name `pr-proof`

## 2. Code

- [x] 2.1 `bin/pr-proof`
- [x] 2.2 `claude/agents/implementer.md`, `claude/agents/eng.md`
- [x] 2.3 `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-70.md`

## 3. Follow-ups (not in this change)

- [ ] 3.1 Fleet `pr-template` check fails when the summary counts are not in the pasted output (`nathan-iel-tran/.github`, own PR)
- [ ] 3.2 Check the stamped head is an ancestor of the PR head
- [ ] 3.3 Add `Bash(pr-proof:*)` to the engineer default allowlist in `bin/team-dispatch`
