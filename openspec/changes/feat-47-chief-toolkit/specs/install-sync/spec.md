## ADDED Requirements

### Requirement: Chief toolkit guard files
`dnw-apply` SHALL also treat `bin/team-chief` (it renders the chief session's permission rules and Discord access file), `claude/hooks/team-chief-calendar-guard.sh` and `claude/agents/chief.md` as guard files: a change to any of them between the applied commit and the new one SHALL produce the same audit line and owner message as the other guard files.

#### Scenario: Chief launcher changed
- **WHEN** a merged change touches `bin/team-chief` after a recorded apply
- **THEN** `audit.log` gains one line naming it and the owner message is sent

#### Scenario: Calendar guard changed
- **WHEN** a merged change touches `claude/hooks/team-chief-calendar-guard.sh`
- **THEN** `audit.log` gains one line naming it and the owner message is sent

### Requirement: Notify defers to the channel relay
`claude/hooks/claude-notify.sh`, run as a `PermissionRequest` or `Notification` hook, SHALL send nothing and exit 0 when `DNW_CHANNEL_RELAY=1` is set, because the chief session's channel already relays its permission prompts to the owner's DM and an idle chief is its normal state. `--message` SHALL send as before whatever that variable says.

#### Scenario: Relayed session
- **WHEN** a `PermissionRequest` event arrives with `DNW_CHANNEL_RELAY=1`
- **THEN** no request is made to Discord and the exit code is 0

#### Scenario: Owner message unaffected
- **WHEN** `claude-notify.sh --message hello` runs with `DNW_CHANNEL_RELAY=1`
- **THEN** the message is sent as before
