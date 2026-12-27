## Why
- An end-to-end probe on 27 Dec 2026 found the chief write guard allowed 5 of 5 writes aimed at a repo it must not touch: `gh issue create`, `comment` and `edit` for another owner's repo and for the engine repo, and `--add-label REVIEWED`.
- The guard checked the command list and body files but never the target repo, so the repo scope in the team config did not bind the chief.

## What changes
- `gh issue create|comment|edit` and `gh search issues|code` need `-R <owner/repo>` (`--repo` too); each repo is checked with the local half of `team_repo_allowed` (new `team_repo_allowed_local`: no network, no topic scope).
- `REVIEWED` (any case, also inside a comma list) is refused in `--add-label`, `--label` and `-l` for every `gh` command the guard allows.
