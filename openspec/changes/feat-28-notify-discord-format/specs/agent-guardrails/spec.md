## ADDED Requirements

### Requirement: Notification format
`claude-notify` SHALL format DMs as Discord markdown: a `### ` header with an emoji, a title and the last path component of the session cwd, then a `-# ` subtitle of host, session tag and (for approvals) tool, then the body. A permission request SHALL use the title `Approval needed` and put the redacted, truncated detail in a fenced code block with every backtick in the detail replaced. An idle notification SHALL use `Waiting for you` and omit the body when it is Claude's default idle text. Any other notification type SHALL use a bell header naming the type. Redaction, truncation, dedupe and `--message` SHALL behave as before.

#### Scenario: Approval with a backtick-laden command
- **WHEN** a permission request carries a command containing three backticks
- **THEN** the message has exactly one opening and one closing fence and the detail holds no backtick

#### Scenario: Secret in the command
- **WHEN** the command contains an Authorization header token
- **THEN** the token does not appear in the message

#### Scenario: Default idle text
- **WHEN** an idle notification carries "Claude is waiting for your input"
- **THEN** the message is the header and subtitle only
