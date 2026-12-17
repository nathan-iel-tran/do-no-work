## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR`, a fake `gh` and a local fake MCP server on an ephemeral port; never the real home, never the network.
- Public repo: placeholders only. Do not touch `bin/team-dispatch` question code or `claude/agents/chief-answer.md` (feat-45).

## 1. Config and path functions
Files: `tests/team_knowledge_test.sh`, `bin/team-lib.sh`, `examples/team/config.json`.
- [x] 1.1 Tests: `knowledge` defaults, a partial object, each bad type and path, unknown sub-key
- [x] 1.2 Tests: `team_knowledge_canon` and `team_knowledge_write_ok` (inside, outside, relative, `..`, symlink escape, dangling symlink, `.git`, settings dir, `config.json`, staging file, empty `write_paths`)
- [x] 1.3 Implement the config checks, the recursive merge and the path functions

## 2. Write guard and after-write
Files: `tests/team_knowledge_test.sh`, `claude/hooks/team-chief-write-guard.sh`, `claude/hooks/team-chief-after-write.sh`.
- [x] 2.1 Tests, guard: allow inside, deny outside by absolute, relative, `..` and symlink, `NotebookEdit` and `MultiEdit`, non-chief and non-file-tool untouched, malformed config, missing config, missing lib, bad JSON input, missing path, empty `write_paths`
- [x] 2.2 Tests, after-write: runs with the edited path, failure exits 2 with its output, no command configured, out-of-scope path reported, non-chief untouched
- [x] 2.3 Implement both hooks

## 3. Search
Files: `tests/team_knowledge_test.sh`, `bin/team-lib.sh`, `bin/team-knowledge`, `tests/help_flags_test.sh`.
- [x] 3.1 Tests: MCP answer (JSON and event-stream), grep fallback labelled with the reason (unreachable, HTTP error, no entry, headers, timeout), no source exits 1, no results stated, byte cap, `team-knowledge` subcommands and usage
- [x] 3.2 Implement `team_knowledge_search` and `bin/team-knowledge`

## 4. Chief
Files: `tests/team_agents_test.sh`, `tests/team_knowledge_test.sh`, `claude/agents/chief.md`, `claude/hooks/team-chief-context.sh`.
- [x] 4.1 Tests: chief tools and frontmatter hooks, search-first, update, staging, secrets, credentials and email rules, body under 120 lines
- [x] 4.2 Tests: context `knowledge` section (sources, reachable, unreachable, unset) and `lessons` section (order, stale last, cap, fence, missing, empty, control characters)
- [x] 4.3 Implement the agent text and the two sections

## 4b. Review fixes (Bash allowlist, search edge cases)
Files: `tests/team_knowledge_test.sh`, `tests/team_agents_test.sh`, `bin/team-lib.sh`, `bin/team-knowledge`, `claude/hooks/team-chief-write-guard.sh`, `claude/hooks/team-chief-after-write.sh`, `claude/agents/chief.md`.
- [x] 4b.1 Tests: every Bash route that writes or reads outside scope is denied and the plain `gh`, `git`, `team-status` and `team-knowledge` forms pass; scratch dir; case-insensitive protected names; `k=08` and blank queries; fenced search output; agent file wiring and timeout
- [x] 4b.2 Implement the Bash allowlist, the scratch dir, case-insensitive protection, `k` normalisation, reason on every failure path, query trim and the fenced CLI output

## 5. Guard list, docs, install
Files: `tests/apply_test.sh`, `tests/install_test.sh`, `bin/dnw-apply`, docs, `changelog.d/feat-46.md`, `TODO.md`.
- [x] 5.1 Tests: the new hook and `chief.md` are guard files; install places the hooks and `team-knowledge` in both modes
- [x] 5.2 Add the guard files, the docs (`team.md`, `config.md`, `hooks.md`, `scripts.md`, `skills.md`, `REFERENCE.md`), the changelog fragment and the TODO entries (feat-47, `Bash` not covered)
- [x] 5.3 Run `openspec validate feat-46-chief-knowledge --strict`, `--all --strict`, every check and the full suite
