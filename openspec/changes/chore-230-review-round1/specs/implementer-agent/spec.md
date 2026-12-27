## ADDED Requirements

### Requirement: Self-review against the reviewer checklist
Before its first push, and before it asks for round 1, the implementer SHALL read the `reviewer` card's `## Checklist` and run it on its own diff, fixing each item it raises. When a reviewer names a finding class, it SHALL fix every instance of that class across the diff, not only the cited line. Items a reviewer lists under `Follow-ups (non-blocking)` SHALL go under `Open` in the hand-back. The review cap and the delta-review rule are unchanged.

#### Scenario: Checklist before round 1
- **WHEN** the implementer has committed its change and has not yet spawned a reviewer
- **THEN** it has run the reviewer checklist on its diff and fixed what it raised

#### Scenario: Named finding class
- **WHEN** a reviewer finds an unquoted path in one call site
- **THEN** the implementer fixes every call site of that class in the diff before the next round
