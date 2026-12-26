## ADDED Requirements

### Requirement: Librarian leaves the config repo clean after a refused night
When the librarian exits 1 because the agent run failed, wrote no valid result, touched a path outside `lessons/`, deleted a lesson or blanked one, it SHALL restore tracked files and remove untracked files in `$TEAM_CONFIG_DIR`, so the next night does not stop at `config repo dirty`. When the restore fails it SHALL say so in the failure and tell the owner to clean the directory by hand.

#### Scenario: Agent writes outside lessons
- **WHEN** the agent run adds a file outside `lessons/`
- **THEN** nothing is committed or pushed, the exit code is 1 and `$TEAM_CONFIG_DIR` has no uncommitted changes

#### Scenario: Agent deletes or blanks a lesson
- **WHEN** the agent run deletes a lesson or leaves it empty
- **THEN** the exit code is 1 and the lesson is back as committed
