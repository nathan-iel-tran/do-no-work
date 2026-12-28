## MODIFIED Requirements

### Requirement: Nightly librarian
`bin/team-librarian` SHALL collect the `## Lessons` sections of PRs merged in learn-scope repos (allowed repos plus `engine_repo`) inside an exact UTC time window, pass them as fenced data to `claude -p --agent librarian` running in `$TEAM_CONFIG_DIR`, and accept only changes under `lessons/`. The watermark is the UTC start time of the last run that recorded its lessons (`$TEAM_STATE_DIR/librarian/watermark`). The window SHALL run from one hour before the watermark, because GitHub search is eventually consistent and a PR merged just before the last run may not have been indexed then, to the start time of this run, and SHALL be searched by timestamp, never by date. It SHALL start no more than 14 days before the run: with no watermark it starts 14 days back, and a watermark older than that SHALL be reported on stderr, in the night log and in the daily log line, naming where the collected window starts. The watermark SHALL advance to the run's start time only once the window's lessons are pushed or there was nothing to commit, and SHALL stay where it was on any earlier failure, so the next run covers the gap. An explicit `--date YYYY-MM-DD` SHALL instead collect that UTC day and neither read nor move the watermark, and `--dry-run` moves nothing. It SHALL collect only from PRs whose author login is in `label_actors` or in `lesson_authors` (case-insensitive) and SHALL log each skipped PR that had lessons with its URL and login. `lesson_authors` is an optional non-empty array of logins without whitespace; a malformed value, or an entry beginning `app/` (which `gh search prs` never reports), SHALL fail the config check with exit 2. Logins are written as `gh search prs` reports them. When `lesson_authors` is unset the accepted extra login SHALL be `<slug>[bot]` of the configured engineer GitHub App, looked up from `eng_app_id_command` and `eng_app_key_command`; when that lookup fails the librarian SHALL log why and collect from `label_actors` alone. `lesson_authors` and the derived login SHALL grant no authority under `label_actors`: labels, roles and answers are still trusted only from `label_actors`. It SHALL bound the agent run by `librarian_timeout_seconds` (default 1800), a timeout failing the night like any agent failure. When the agent run fails, times out or leaves no valid result file, the script SHALL put `lessons/` back to its committed state (the repo was clean when the run began) with `git checkout` and `git clean` that name `lessons/` only, so the next night is not blocked by a dirty repo; a reset that fails SHALL be reported with the failure. Lesson files SHALL carry `last_verified`. Every night, with or without lessons, the script SHALL flag each lesson whose `last_verified` is more than `stale_after_days` before today with `stale: true` and a `stale_reason`, in the same commit and counted in the summary; lessons are never deleted. It SHALL make at most one commit per night, with the message `librarian: +<added> lessons, <merged> merged, <stale> flagged stale`, then `git pull --rebase` and a plain `git push` with no force flag. On a rebase conflict it SHALL abort the rebase, keep the commit local, notify the owner and exit 1. It SHALL run `reindex_command` only when set and SHALL append one line to today's `daily_log` section when set. No other team command SHALL run `reindex_command`.

#### Scenario: Night with lessons
- **WHEN** two merged PRs in allowed repos carry `## Lessons` and the agent reports 1 added, 1 merged, 0 stale
- **THEN** one commit `librarian: +1 lessons, 1 merged, 0 flagged stale` is pushed without `--force` and the daily log gains one librarian line

#### Scenario: Engineer App lessons
- **WHEN** `lesson_authors` is unset, the engineer App's slug is `eng-bot`, `label_actors` does not list it and a merged PR authored by `eng-bot[bot]` carries `## Lessons`
- **THEN** its lessons reach the agent and `eng-bot[bot]` still cannot satisfy a `label_actors` check

#### Scenario: Explicit lesson authors
- **WHEN** `lesson_authors` is `["trusted-bot"]`
- **THEN** a PR by `trusted-bot` is collected, a PR by any other login outside `label_actors` is skipped and logged, and the engineer App is not looked up

#### Scenario: Malformed lesson authors
- **WHEN** `lesson_authors` is `"eng-bot[bot]"` (not an array) or `[]`
- **THEN** the librarian exits 2 with `lesson_authors must be a non-empty array of strings without whitespace` and collects nothing

#### Scenario: App-form entry
- **WHEN** `lesson_authors` is `["app/eng-bot"]`
- **THEN** the librarian exits 2 with `lesson_authors must not hold app/<slug>` and collects nothing

#### Scenario: App lookup fails
- **WHEN** `lesson_authors` is unset and the App lookup answers 401 or returns an unusable slug
- **THEN** the librarian exits 0, logs why, and collects from `label_actors` alone
