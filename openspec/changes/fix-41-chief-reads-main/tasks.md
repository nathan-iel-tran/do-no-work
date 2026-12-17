## 1. Guard

- [x] 1.1 Tests in `tests/team_knowledge_test.sh`: allowed `gh api` GET reads and `gh search code`, denied methods, fields, input, headers, graphql and non-repo endpoints
- [x] 1.2 Allow them in `team_knowledge_bash_ok` (`bin/team-lib.sh`)

## 2. Context and agent

- [x] 2.1 Tests in `tests/team_hooks_test.sh` for the `default branch heads` section
- [x] 2.2 `section_heads` in `claude/hooks/team-chief-context.sh`
- [x] 2.3 `Reading repos` rule in `claude/agents/chief.md`

## 3. Docs

- [x] 3.1 `docs/hooks.md`, `docs/skills.md`, `docs/team.md`, changelog fragment
- [x] 3.2 `openspec validate fix-41-chief-reads-main --strict` and `openspec validate --all --strict`
