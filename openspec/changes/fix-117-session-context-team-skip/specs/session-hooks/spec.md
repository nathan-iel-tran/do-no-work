## ADDED Requirements

### Requirement: Unattended team roles get no session context
The `session-context` hook SHALL print nothing and exit 0 when `DNW_TEAM_ROLE` is set to any value other than `chief`, so an unattended run that reads untrusted input receives neither the owner's routine nor any knowledge-base content. When the variable is unset or is `chief` the hook SHALL behave as in the session context requirement.

#### Scenario: Engineer run
- **WHEN** `DNW_TEAM_ROLE` is `eng` or `designer`
- **THEN** the hook prints nothing and exits 0

#### Scenario: Chief or interactive session
- **WHEN** `DNW_TEAM_ROLE` is `chief` or unset
- **THEN** the hook injects the context as before
