## ADDED Requirements

### Requirement: Librarian restores lessons after a refused night
When the librarian refuses a night because the agent touched `lessons/README.md`, deleted a lesson or blanked one, it SHALL restore `lessons/` the same way it does after a failed, timed-out or result-less agent run (the `git checkout` and `git clean` calls name `lessons/` only), so the next night does not stop at `config repo dirty`. A path outside `lessons/` is named in the failure and left for the owner, because other team jobs may write there.

#### Scenario: Agent deletes or blanks a lesson
- **WHEN** the agent run deletes a lesson or leaves it empty
- **THEN** the exit code is 1 and the lesson is back as committed

#### Scenario: Agent writes outside lessons
- **WHEN** the agent run adds a file outside `lessons/`
- **THEN** nothing is committed or pushed, the exit code is 1, the path is named, new files under `lessons/` are removed and the file outside `lessons/` is left in place
