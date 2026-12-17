## Why
The team has one engineer role. Frontend work needs a different one: it must follow the target repo's design files, drive a real browser, and show before and after screenshots. The owner wants engineer roles as a general mechanism, with a designer as the first.

## What Changes
- **Role registry** (`config.json` key `roles`): a map from role name to `{agent, label, allowed_tools?, mcp_servers?, proof}`. `eng` is implicit and the default. The config is validated strictly: unknown keys, a missing agent file, a label other than `role:<name>`, and any tool grant that reaches `gh pr merge`, `gh issue edit`, `gh label`, `gh api` or the dispatcher's deny rules are all errors.
- **Dispatcher routing** (`bin/team-dispatch`): an issue with exactly one trusted `role:<name>` label for a configured role runs that role's agent with its tools and, when `mcp_servers` is set, `--mcp-config` plus `--strict-mcp-config`. Two role labels or an unknown role label: no run, `needs-human` with the reason. A `role:` label counts only when applied by a `label_actors` login. The role is kept in the run record so a resume uses the same one.
- **Proof gate**: for a role with `proof: "screenshots"` the post-run check refuses a PR whose `## Proof` section holds no image link.
- **Designer agent** (`claude/agents/designer.md`): built from `eng.md`, plus the owner's UI rules (project design files first, `impeccable` as the one taste skill, headless browser through the chrome-devtools MCP at 390px then desktop, before and after screenshots, one fix batch and one confirm round, no reduced-motion opt-outs).
- **Status**: `team-status` shows `role=<name>` on runs of a non-default role.
- **Label**: `role:design` is created through `ensure_label`.
- **Chief**: one line, add `role:design` next to `ready` on frontend or visual work.
- Docs, `examples/team/` config, tests, `changelog.d/feat-50.md`.

## Non-goals
- No change to who may apply `ready`, the deny list, the approval-bound issue text or any guard hook.
- No role-specific model, effort or prompt keys; a role is an agent file plus tools plus MCP servers.
- The dispatcher does not install skills or MCP servers; the owner does, on the host.

## Impact
- Guard files: `bin/team-dispatch` and `bin/team-lib.sh` are on the `dnw-apply` alert list. A role can grant an engineer more tools (for example a browser MCP), which is new authority; it is bounded by the config being the owner's private file, the forbidden-grant validation, the per-run deny list that always applies, and the actor check on role labels.
- Already-installed machines: a config without `roles` behaves exactly as today. A role needs its agent file installed (`dnw-apply`) and, for the designer, the skills and MCP server the docs list.
- Files: `bin/team-dispatch`, `bin/team-lib.sh`, `claude/agents/designer.md`, `claude/agents/chief.md`, `examples/team/config.json`, `tests/team_lib_test.sh`, `tests/team_roles_test.sh`, `tests/team_agents_test.sh`, docs, `changelog.d/feat-50.md`.
