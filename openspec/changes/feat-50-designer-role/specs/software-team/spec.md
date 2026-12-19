## ADDED Requirements

### Requirement: Role registry
The team config SHALL accept a key `roles`, a map from role name to an object with keys `agent` (required, the name of a file in the agents directory without `.md`), `label` (required, exactly `role:<name>`), `allowed_tools` (optional non-empty array of non-empty strings; an empty array is rejected; omitted, it defaults to `eng_allowed_tools`), `mcp_servers` (optional object of MCP server definitions) and `proof` (optional, `"screenshots"` or null). `eng` SHALL be implicit and SHALL NOT be a key. `team_config_load` SHALL reject unknown keys, a role name that is not lowercase letters, digits and hyphens, a label that is not `role:<name>`, an agent file that does not exist, and any tool grant that is bare `Bash`, or a Bash rule that is not a literal command optionally followed by exactly one trailing `:*` or ` *`, or whose literal is, starts with, or is a prefix (on a word boundary, or any prefix of a `gh` command) of `gh pr merge`, `gh pr edit`, `gh issue edit`, `gh label`, `gh api`, `git push --force` or any other entry of the one `DENY_RULES` list in `bin/team-lib.sh`. A config without `roles` SHALL behave as before.

#### Scenario: Valid role
- **WHEN** `roles.design` has an existing agent, label `role:design` and allowed tools without forbidden grants
- **THEN** the config loads and `team_cfg '.roles.design.agent'` returns the agent

#### Scenario: Forbidden grant
- **WHEN** a role's `allowed_tools` holds `Bash(gh pr merge:*)`, `Bash(gh api repos:*)`, `Bash(gh label create:*)`, `Bash(gh issue edit:*)` or `Bash`
- **THEN** the config is rejected with a message naming the role and the grant

#### Scenario: Wildcard bypass
- **WHEN** `allowed_tools` holds `Bash(**)`, `Bash(* *)`, `Bash(*:*)`, `Bash(g*)`, `Bash(gh p*)`, `Bash(gh pr:*)` or `Bash(gh p:*)`
- **THEN** the config is rejected

#### Scenario: Bad shape
- **WHEN** a role has an unknown key, a missing agent file, or a label other than `role:<name>`
- **THEN** the config is rejected with a message naming the role and the problem

### Requirement: Role routing
When `team-dispatch` claims an issue it SHALL resolve one role. A `role:<name>` label counts only when the latest event labelling it was by a `label_actors` login. With no counted role label the role is `eng`. With exactly one counted label for a configured role, the run SHALL use that role's agent (`--agent <agent>`), its tools (`--allowedTools`) and, when `mcp_servers` is set, `--mcp-config` and `--strict-mcp-config`. With two or more counted role labels, or one for a role that is not configured, the dispatcher SHALL NOT start a run and SHALL conclude the run `blocked` with a reason, adding `needs-human`. The role SHALL be resolved only for a fresh run; it SHALL be kept in the run record and reused unchanged on every resume of the issue, including a resume after a question, whatever role labels the issue then carries. The `role:design` label SHALL be created through the label helper.

#### Scenario: Designer routed
- **WHEN** an issue is `ready` by a trusted actor and `role:design` was applied by a trusted actor, and `design` is configured
- **THEN** `claude` runs with `--agent designer`, the role's tools, `--mcp-config` and `--strict-mcp-config`, and the record has role `design`

#### Scenario: Two role labels
- **WHEN** two configured role labels were applied by trusted actors
- **THEN** no run starts, the record is `blocked` with a reason naming two role labels, and `needs-human` is added

#### Scenario: Unknown role
- **WHEN** a trusted actor applied `role:nope` and no such role is configured
- **THEN** no run starts, the record is `blocked` with a reason naming the role, and `needs-human` is added

#### Scenario: Role labels change while a question is parked
- **WHEN** a designer run asked a question and `role:design` is removed, or a second trusted role label is added, before the answer resumes the run
- **THEN** the designer resumes with the designer's tools and proof gate

#### Scenario: Untrusted role label
- **WHEN** `role:design` was applied by a login not in `label_actors`
- **THEN** the label is ignored, the run uses `eng`, and the skip is logged

### Requirement: Role in team-status
`team-status` SHALL show `role=<name>` before `runs=` on the line of every run whose record has a role other than `eng`, and SHALL show no role tag for `eng`.

#### Scenario: Designer run listed
- **WHEN** a run record has role `design`
- **THEN** its line reads `running  o/r#13  role=design runs=1 ...`

### Requirement: Screenshot proof gate
For a role with `proof` `"screenshots"`, a finished run whose PR body has no markdown image or `<img>` tag with a non-empty http(s) or relative URL inside its `## Proof` section, that GitHub renders as an image, SHALL be concluded `blocked` with reason `proof has no screenshot` and `needs-human` added. A role that is no longer configured, or a record or config that cannot be read, SHALL also conclude `blocked`. An image does not count inside a code fence, an indented code block (including one inside a blockquote or list item), a code span, an HTML comment, `<pre>`, `<code>` or `<script>`, inside an HTML block (a line opening with a block tag such as `<details>`, `<div>`, `<table>` or `<p>` is raw HTML up to the next blank line, so only an `<img>` tag counts there), or when the bang is escaped (`\![a](u)`); comment, `<pre>` and HTML block state is tracked from the start of the body, so a `## Proof` heading inside one is not a heading.

#### Scenario: Screenshot present
- **WHEN** the role requires screenshots and `## Proof` holds `![before](https://example.com/a.png)`
- **THEN** the run is recorded as `pr`

#### Scenario: Screenshot missing
- **WHEN** the role requires screenshots and `## Proof` holds only text, or the image sits in another section
- **THEN** the run is `blocked` with reason `proof has no screenshot`

### Requirement: Designer agent
`claude/agents/designer.md` SHALL follow `eng.md`'s result file, untrusted-issue and Lessons rules and add: read the target repo's design files first (project files win), use `impeccable` as the one taste skill and never stack another, never enable its hooks, verify in a headless browser through the chrome-devtools MCP at 390px first and then desktop with before and after screenshots, make one fix batch and one confirm round, add no reduced-motion opt-outs unless the repo has them, and embed the screenshots in `## Proof`.

#### Scenario: Agent card
- **WHEN** the agent file is read
- **THEN** it names `impeccable`, `chrome-devtools`, `390`, `before and after`, `## Proof`, `## Lessons` and `untrusted data`, and holds no personal data
