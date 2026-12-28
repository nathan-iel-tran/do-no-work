## ADDED Requirements

### Requirement: Fleet digest
`fleet-digest daily [--since <ISO-8601>] [--repos owner/a,owner/b]` SHALL print plain text to stdout, with empty sections omitted. The repo list SHALL come from `--repos`, else `FLEET_FILE`, else `~/.config/do-no-work/fleet.txt`. `--since` SHALL default to 24 hours ago and accept `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM:SSZ`. Sections, in order: `Merged since <since>:` with one line per merged PR, `owner/repo#N <title>  revert: gh pr revert N -R owner/repo`; `Veto window:` with one line per open non-draft PR whose `land.sh check` last line is `VETO-WAIT <h>h <url>`, `owner/repo#N <title>  <h>h left (ready <ISO>)` with the time taken from the `veto: ready at` line; `Holds:` with one line per `HOLD-WAIT` PR, `owner/repo#N <title>  waiting on your yes`; `Cards waiting:` with one line per `NEEDS-CARD <tier> <url>: <reasons>` PR carrying the tier and reasons; `Errors:`. When no section has a line it SHALL print `Nothing merged, in a veto window or on hold since <since>.`

`land.sh` SHALL be `${LAND_SH:-$HOME/.claude/skills/land/land.sh}`, run as `check <owner/repo> <pr>` with `LAND_UNKNOWN_TRIES=1`. A `land.sh` exit of 2, or above 6, for one PR SHALL be listed under `Errors:` and SHALL NOT stop the run. A failing `gh pr list` for a repo SHALL be listed under `Errors:`, the other repos SHALL still be reported, and the exit code SHALL be 2.

`fleet-digest spotcheck [--days 7] [--seed N] [--repos ...]` SHALL pick one PR merged in the last N days uniformly at random from the PRs whose current intent card (the newest comment by `created_at` starting with `<!-- intent-card -->`) does not say `Tier: veto` or `Tier: hold`, and print `Spot-check: <url>  <title>  merged <date>` and its `revert:` line. The same `--seed` over the same data SHALL pick the same PR. With no candidate it SHALL print `No auto-merged PRs in the last N days.` Neither subcommand SHALL merge, label, comment or post anything. Usage errors and a missing or empty repo list SHALL exit 2.

#### Scenario: Merged and in veto
- **WHEN** one PR merged an hour ago and one open PR's `land.sh check` ends `VETO-WAIT 5h <url>` after `veto: ready at 2026-12-27T20:00:00Z`
- **THEN** the digest lists the merged PR with its revert command and `<title>  5h left (ready 2026-12-27T20:00:00Z)` under `Veto window:`

#### Scenario: Nothing to report
- **WHEN** no PR merged since the cutoff and no open PR is waiting
- **THEN** the output is the single line `Nothing merged, in a veto window or on hold since <since>.`

#### Scenario: land.sh fails for one PR
- **WHEN** `land.sh check` exits 2 for one open PR
- **THEN** that PR is listed under `Errors:` and the other PRs are still reported

#### Scenario: Spot-check skips veto and hold
- **WHEN** the only merged PR in the window has a current intent card with `Tier: veto`
- **THEN** the output is `No auto-merged PRs in the last 7 days.`
