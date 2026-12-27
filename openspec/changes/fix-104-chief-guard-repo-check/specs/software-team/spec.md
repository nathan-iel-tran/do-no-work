## ADDED Requirements

### Requirement: Chief gh writes name an allowed repo
`team-chief-write-guard` SHALL deny a chief `gh issue create|comment|edit` or `gh search issues|code` command that has no `-R`/`--repo` value, and any such command whose `-R`/`--repo` repo `team_repo_allowed_local` rejects (not matched by `allow_repos`, matched by `deny_repos`, the `engine_repo`, or the private config repo). The check SHALL make no network call. It SHALL deny the label `REVIEWED`, in any case or comma list, in `--add-label`, `--label` and `-l`.

#### Scenario: Write aimed at another repo
- **WHEN** the chief runs `gh issue comment -R someone/else 12 --body-file <scratch file>`
- **THEN** the guard denies the call

#### Scenario: Write without a repo
- **WHEN** the chief runs `gh issue edit 12 --add-label ready`
- **THEN** the guard denies the call

#### Scenario: Engine repo
- **WHEN** the chief runs `gh issue create -R <engine_repo> --title t`
- **THEN** the guard denies the call

#### Scenario: Review label
- **WHEN** the chief runs `gh issue edit -R <allowed repo> 12 --add-label REVIEWED`
- **THEN** the guard denies the call
