## ADDED Requirements

### Requirement: Lessons are scoped to their own repo
`bin/team-dispatch` SHALL select the lessons for a repo with one function, `lessons_for_repo`. A lesson file under `lessons/` SHALL be eligible for repo R only when its front matter `repos` is exactly R and every entry of `sources` is a pull request URL of R (`https://github.com/<owner>/<name>/pull/<n>`), comparing whole `owner/name` values ignoring case. The front matter SHALL be read strictly: the first line is exactly `---` and the next line that is exactly `---` ends it, and nothing after that is read as front matter; every line inside is `key: value` with a plain key at column 0 or an item `- value` of the block list the line before it belongs to; `repos`, `sources`, `last_verified` and `stale` appear at most once and `repos` and `sources` exactly once; a list is a complete one-line `[a, b]` or a block list; an empty or duplicate entry is rejected, one matching pair of outer quotes is stripped and any other quote or bracket is rejected. A lesson that breaks any of this, with missing, empty or unreadable `repos` or `sources`, or with `stale: true`, SHALL NOT be eligible. Eligible lessons SHALL be ranked by number of sources (most first), then `last_verified` (newest first), then file name, and the existing limits on count and size SHALL apply. This SHALL replace the clause of the chief answer pass that reads lessons whose `repos` list names the repo. A read or parse error SHALL fail the lessons source as any other failed source of the chief answer pass and SHALL NOT fall back to unfiltered lessons.

#### Scenario: Lesson for one repo
- **WHEN** a lesson lists `repos: [o/app]` and sources that are all pull requests of `o/app`
- **THEN** it is used for `o/app`

#### Scenario: Lesson for two repos
- **WHEN** a lesson lists `repos: [o/app, o/web]`
- **THEN** it is used for neither repo

#### Scenario: Lesson with a source from another repo
- **WHEN** a lesson lists `repos: [o/app]` and one source is a pull request of `o/web`
- **THEN** it is not used for `o/app`

#### Scenario: Name that starts like the repo
- **WHEN** a lesson lists `repos: [o/app-api]`
- **THEN** it is not used for `o/app`

#### Scenario: Read error
- **WHEN** a lesson file cannot be read
- **THEN** the lessons source fails and no lessons are passed on
