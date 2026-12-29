## MODIFIED Requirements

### Requirement: Guard change alert
`dnw-apply` SHALL treat `claude/hooks/autonomy-gate.sh`, `autonomy-toggle.sh`, `gate-self-merge.sh`, `openspec-autonomy.sh`, `claude/settings.example.json`, and the software-team files that decide what an unattended agent may do (`bin/team-dispatch`, `bin/team-lib.sh`, `bin/team-authority.sh`, `bin/team-recovery-lib.sh`, `claude/agents/eng.md`, `claude/agents/designer.md`, `claude/agents/chief.md`, `claude/hooks/team-chief-write-guard.sh` and `claude/hooks/team-chief-after-write.sh`) as guard files. When any of them differs between the previously applied commit and the new one, it SHALL append `<UTC timestamp> <old7>..<new7> <files>` to `<state>/audit.log` and send the owner a message through `~/.claude/hooks/claude-notify.sh --message` that names the commits, the changed guard files and the audit path. It SHALL NOT alert on the first run, when no applied commit is recorded or the recorded one is unknown to the checkout. A missing notifier or a failed send SHALL print a warning, not stop the apply.

#### Scenario: Guard hook changed
- **WHEN** a merged change touches `claude/hooks/autonomy-gate.sh` after a recorded apply
- **THEN** `audit.log` gains one line naming that file, the owner message is sent, and the summary says `guard change yes`

#### Scenario: Dispatcher changed
- **WHEN** a merged change touches `bin/team-dispatch`, `bin/team-authority.sh`, `bin/team-recovery-lib.sh` or `claude/agents/eng.md` after a recorded apply
- **THEN** `audit.log` gains one line naming the file and the owner message is sent

#### Scenario: Non-guard change
- **WHEN** a merged change touches only `bin/` files other than the software-team guard files
- **THEN** no audit line is written and no message is sent

#### Scenario: Notification fails
- **WHEN** a guard file changed and the send fails
- **THEN** a `Discord notify failed` warning is printed, `audit.log` still has the line, and the applied commit is recorded
