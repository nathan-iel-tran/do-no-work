## 1. Card
- [x] 1.1 Failing tests in `tests/implementer_agent_test.sh`: front matter keys, tool list, description routing, body size, review-before-push, fresh reviewer per round, delta only, foreground CI wait, six hand-back lines, early hand-back triggers, never labels or merges, no headless protocol, the `reviewer.md` `## Re-review` section, the autobuild skill and the docs
- [x] 1.2 `claude/agents/implementer.md`
- [x] 1.3 `claude/agents/reviewer.md`: `## Re-review` section with the delta rule and the `Notes` list

## 2. Skill and docs
- [x] 2.1 `claude/skills/autobuild/SKILL.md`: `implementer` as the agent type, no "don't review" briefs, fresh final-head reviewer, the card's hand-back lines
- [x] 2.2 `docs/skills.md` card and autobuild description, `docs/REFERENCE.md`, `README.md`, `docs/install.md`, `claude/CLAUDE.md.example` Agents line
- [x] 2.3 `changelog.d/feat-65.md`

## 3. Proof
- [x] 3.1 Nesting probes: a spawned agent spawns a `reviewer` and resumes it by agent ID; one level down the reply reaches the sender only while it keeps making tool calls
- [x] 3.2 Trial the card on a docs-only task and on a seeded BLOCK in throwaway worktrees, not pushed: review before push, fresh reviewer per round, six-line hand-back; fix the card for what the trials show
- [x] 3.3 Independent review of the diff to PASS; full suite (the bash 3.2 run is CI's macOS leg); `openspec validate --all --strict`

## 4. Follow-ups, not in this PR
- [ ] 4.1 `claude/hooks/openspec-autonomy.sh` auto-allows `git <sub>` and `cd`, not `git -C <dir> <sub>`, `env -C` or `diff --output=`, the forms the card mandates; check whether a hands-off `implementer` gets prompted or denied in an unattended session and widen the allow list with its failing test first (guard hook contract: the owner is alerted)
- [ ] 4.2 After #145 lands, fold autobuild rules 5 and 7 into the card so the precedence sentence can go
