## ADDED Requirements

### Requirement: Rules gate
`rules-gate` SHALL load every `*.md` file in `rules.d/` beside the hooks directory, in sorted filename order, and match each enabled rule against the tool input: `event: bash` against the Bash command, `event: file` against the new content of Edit, Write and MultiEdit (and, when the rule has a `path` glob, only when the file path matches it). A rule has `name`, `event`, `pattern` (Python regex), `action` (`warn` default, or `block`), optional `enabled` (default true), optional `path`, and a `message` from frontmatter or the body. On a `block` match it SHALL answer `deny` with the message. On a `warn` match it SHALL surface the message as `additionalContext` and `systemMessage` without a permission decision. With several matches, any `block` wins and every message is listed. It SHALL make no decision when nothing matches or `rules.d/` is absent.

#### Scenario: Block match
- **WHEN** a `block` rule with event `bash` matches the command
- **THEN** the answer is `deny` and the reason holds the rule's message

#### Scenario: Warn match
- **WHEN** a `warn` rule matches
- **THEN** the output carries the message as `additionalContext` and has no `permissionDecision`

#### Scenario: File rule with path
- **WHEN** a `file` rule has `path: "*.sh"` and the edit targets `a.md`
- **THEN** the rule does not apply

### Requirement: Rule loading protections
`rules-gate` SHALL skip a rule, naming the file and reason once on stderr, when its frontmatter is missing or malformed, a required field is missing, the event or action is unsupported (including `prompt` and `stop`), the regex does not compile, the pattern exceeds 512 characters, or the file exceeds 64 KiB. It SHALL also skip a rule whose file is not a regular file or whose frontmatter holds a block scalar, accept a BOM and CRLF, and report input over 256 KiB as truncated while matching its head and tail. Where `setitimer` is unavailable it SHALL report that the per-regex timeout is unavailable and still run rules under the total budget. It SHALL skip malformed tool input with a message. It SHALL load at most 100 rules, SHALL abandon a single regex match after 25 ms and warn once, and SHALL never exit non-zero because of a rule.

#### Scenario: Broken rule among good ones
- **WHEN** `rules.d/` holds a rule with an invalid regex and a valid blocking rule that matches
- **THEN** stderr names the invalid file and the answer is still `deny` from the valid rule

#### Scenario: Catastrophic regex
- **WHEN** a rule's pattern backtracks catastrophically on the input
- **THEN** the match is abandoned within the timeout, a warning is written, and the call is not blocked by that rule

### Requirement: Rules install with hooks
The installer SHALL place `claude/rules.d/*.md` at `~/.claude/rules.d/`, alongside `~/.claude/hooks/`, and `rules-gate` SHALL read them from there.

#### Scenario: Installed
- **WHEN** `install.sh` runs
- **THEN** each repo rule file exists under `~/.claude/rules.d/`
