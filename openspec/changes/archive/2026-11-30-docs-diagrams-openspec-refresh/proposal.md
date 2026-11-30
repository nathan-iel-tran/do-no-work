## Why

The `SessionStart` and `PostToolUse` context hooks (`session-context`, `compact-reinject`, `auto-ff-pull`, `precommit-install`, `post-pr-create`) have no spec, so their behaviour is only written down in `docs/hooks.md`. The README also has no single place that lists every diagram, and the session-start fan-out has no picture.

## What Changes

- New capability spec `session-hooks` describing the five hooks as the code implements them today.
- New diagram `docs/diagrams/session-start` (light and dark) and an index page `docs/diagrams.md` listing all five diagrams.
- `CLAUDE.md` refreshed: capability count, the "not yet specified" list, pointer to `docs/diagrams.md`.
- README links the diagram index.
- Changelog fragment `changelog.d/docs-7.md`.

## Non-goals

- No hook, installer or settings change. Behaviour is unchanged.
- No spec for `claude/skills/`, `claude/commands/` or the remaining `bin/` scripts.
- Capabilities that other open changes already introduce (`rules-gate`, `worktree-guard`, `guard-log`, `autobuild-skill`, `backlog-flip-todo`) are left to those changes.

## Impact

- Guard hooks and deny rules: not touched. An agent can do nothing afterwards that it could not before.
- Already-installed machines need nothing beyond `git pull`; no installed file changes.
- Specs: `session-hooks` (new). Docs: `docs/diagrams.md`, `docs/diagrams/session-start*`, `README.md`, `CLAUDE.md`.
