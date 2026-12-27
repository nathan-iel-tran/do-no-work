## Why
A user or project subagent with a built-in's name replaces the built-in. The built-in `general-purpose` agent loads every tool, the skill listing and every MCP schema on each spawn, none of which a catch-all lookup uses.

- Before (7 days to 27 Dec 2026, local transcripts, list prices): `general-purpose` cost $697.36 over 214 runs and 13,463 calls, with a mean first-turn context of 59.7K (Opus), 68.4K (Sonnet) and 50.8K (Fable) tokens, against 27.2K for `implementer`. The estimate is about 39K tokens per call of tool schemas and skill listing it never uses, about $135 a week.
- `Explore` ran 2 times on Opus ($3.09, 54 calls, first turn 43.5K), where Haiku does the same read-only search.
- Override by name works on Claude Code 2.1.336 at project scope. Two headless runs from scratch directories on 27 Dec, same prompt, Sonnet: with a `general-purpose` card of this shape the first turn wrote 5,741 cache tokens; the built-in wrote 23,286 (75% less). User scope, where this repo installs cards, was not measured.

## What Changes
- **`general-purpose`** (`claude/agents/general-purpose.md`): tools Read, Edit, Write, Glob, Grep, Bash, WebFetch, WebSearch (an allowlist, no `Agent`, `Skill` or MCP tool, no `disallowedTools`), `model: inherit`.
- **`Explore`** (`claude/agents/Explore.md`): tools Read, Glob, Grep, Bash, WebFetch, WebSearch, `model: haiku`, `omitClaudeMd: true`, `autoCompactWindow: 100000`.
- New capability spec `builtin-override-cards`.
- Docs (`docs/skills.md`, `docs/REFERENCE.md`), `tests/builtin_override_cards_test.sh`, `changelog.d/feat-181.md`.

## Non-goals
- No installer change: both installers already place every `claude/agents/*.md` through the install manifest.
- No change to any other card, hook or deny rule.

## Impact
- Removing the file from `~/.claude/agents/` brings the built-in back.
- After install, check `claude agents` lists `general-purpose` and `Explore` as user agents, then re-measure the first-turn context.
