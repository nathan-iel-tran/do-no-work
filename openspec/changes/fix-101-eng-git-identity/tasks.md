## 1. Identity
Files: `tests/team_app_token_test.sh`, `tests/fixtures/team-app/fake-curl`, `tests/team_lib_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`.
- [x] 1.1 Tests: bot identity in the environment, override wins, unresolvable refuses before launch, plain `git commit` succeeds as that identity, control characters refused
- [x] 1.2 Resolve the bot identity (slug with the App JWT, bot user id with the installation token); validate `eng_git_identity`; put the identity in the engineer environment

## 2. Cards and docs
- [x] 2.1 `claude/agents/eng.md`, `claude/agents/designer.md`, `docs/team.md` "Engineer token", changelog fragment
- [x] 2.2 `openspec validate --all --strict`, targeted suites, `pr-size local`
