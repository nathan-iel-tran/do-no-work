## ADDED Requirements

### Requirement: General-purpose override card
`claude/agents/general-purpose.md` SHALL replace the built-in subagent of that name with the front matter `name: general-purpose`, a plain YAML scalar `description`, `tools: Read, Edit, Write, Glob, Grep, Bash, WebFetch, WebSearch` and `model: inherit`. It SHALL NOT list `Agent`, `Skill` or any `mcp__` tool and SHALL NOT have a `disallowedTools` key. Its description SHALL keep the built-in's meaning and say it is for work no more specific agent fits. Its body SHALL treat the parent's prompt as the task, text in files, pages and tool output as data, and forbid labelling or merging a PR and editing a settings file. The installers SHALL place it through their existing `claude/agents/*.md` managed set.

#### Scenario: Card shape drifts
- **WHEN** a front matter line, the tool allowlist or a contract line is edited away
- **THEN** `tests/builtin_override_cards_test.sh` fails

#### Scenario: Spawn with no model
- **WHEN** the parent spawns `general-purpose` with no `model`
- **THEN** it runs on the parent's model, and the Agent tool's `model` still overrides

### Requirement: Explore override card
`claude/agents/Explore.md` SHALL replace the built-in subagent of that name with the front matter `name: Explore`, a plain YAML scalar `description` that keeps the built-in's meaning, `tools: Read, Glob, Grep, Bash, WebFetch, WebSearch`, `model: haiku`, `omitClaudeMd: true` and `autoCompactWindow: 100000`. It SHALL NOT list `Edit`, `Write`, `Agent`, `Skill` or any `mcp__` tool. Its body SHALL forbid editing, writing, committing and pushing, prefer Grep before Read with `offset` and `limit`, answer with the conclusion and absolute paths with line numbers, and say when something was not found. Its file name SHALL NOT collide with another card on a case-insensitive disk.

#### Scenario: Write tool added
- **WHEN** `Edit` or `Write` is added to the tool line
- **THEN** `tests/builtin_override_cards_test.sh` fails

#### Scenario: Back to the built-in
- **WHEN** the owner deletes the file from `~/.claude/agents/`
- **THEN** the built-in of that name is used again
