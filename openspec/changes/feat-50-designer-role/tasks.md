## How to work this change
- Test first for every group. Bash 3.2 and BSD tools, `#!/bin/bash`. Functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh` and `claude` on `PATH`; never the network.
- Public repo: placeholders only.
- Dispatcher changes live in their own functions; new dispatcher cases live in `tests/team_roles_test.sh`.

## 1. Registry
Files: `tests/team_lib_test.sh`, `bin/team-lib.sh`.
- [x] 1.1 Tests: valid role loads; unknown key, bad label, missing agent, `eng` key, forbidden grants rejected; no `roles` unchanged
- [x] 1.2 Implement the checks in `_TEAM_CFG_CHECKS` and `team_roles_check`

## 2. Routing
Files: `tests/team_roles_test.sh`, `bin/team-dispatch`.
- [x] 2.1 Tests: designer routed with agent, tools and mcp flags; default tools fallback; eng unchanged; two roles, unknown role, untrusted label; role kept on resume
- [x] 2.2 Implement `resolve_role`, `role_setup`, record `role`, `role:design` in `ensure_label`

## 3. Proof gate
Files: `tests/team_roles_test.sh`, `bin/team-dispatch`.
- [x] 3.1 Tests: image in `## Proof` passes; text only, image in another section and a `proof: null` role
- [x] 3.2 Implement `proof_ok` in `finalize_pr`

## 4. Designer agent, chief, docs
Files: `tests/team_agents_test.sh`, `claude/agents/designer.md`, `claude/agents/chief.md`, `examples/team/config.json`, `docs/team.md`, `changelog.d/feat-50.md`.
- [x] 4.1 Tests: designer card contents; chief names `role:design`; example config loads
- [x] 4.2 Write the agent, the chief line, the example and the docs

## 5. Finish
- [x] 5.1 Targeted suites (run-all --only team_*, apply, docs_links, changelog, public_safety, portability) and shellcheck green; `openspec validate feat-50-designer-role --strict` clean; TODO current
