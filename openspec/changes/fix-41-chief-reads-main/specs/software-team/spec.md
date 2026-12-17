## MODIFIED Requirements

### Requirement: Chief of staff session
`claude/agents/chief.md` SHALL instruct the chief to turn requests into issues in the right allowed repo, apply `ready` only to buildable issues, open an `epic` issue with a design doc and child-issue links for cross-repo work, never implement code, answer an open `question` issue from the owner's memory and personal context with a comment headed `team answer` and relabel it `ready` removing `question` (or add `needs-human` removing `question` when it cannot answer and tell the owner), read progress from `team-status`, read a repo's code and docs from GitHub's default branch with `gh api` GET reads, `gh search code` and `gh pr list` and never from a local checkout, and tell the owner to `/clear` when a thread is finished. `claude/hooks/team-chief-context.sh`, wired under `SessionStart` with matcher `startup|clear|compact`, SHALL act only when the input's `agent_type` is `chief` or `DNW_TEAM_ROLE=chief`, and then emit one SessionStart `additionalContext` holding the config summary, `chief.md`, the `memory_index` file, today's `daily_log` section, the open `question` issues in their own section and the open `ready` and `claimed:eng` issues in allowed repos and, when `allow_topic` is set, a `default branch heads` section with each in-scope repo's default-branch head SHA, each clipped as the design says. It SHALL always exit 0. `team-chief-write-guard` SHALL allow the chief's Bash `gh api` only as a GET of one `repos/<owner>/<repo>/...` endpoint with an `Accept` header, `--jq`, `--paginate` and similar read flags, and SHALL deny any other method, `-f`/`-F`/`--field`/`--raw-field`, `--input`, `--hostname`, any other header, graphql and any other endpoint.

#### Scenario: Chief session after clear
- **WHEN** the hook runs with `source` `clear` and `agent_type` `chief`
- **THEN** the context contains the `chief.md` text, today's daily-log section and one line per open `ready` issue in an allowed repo

#### Scenario: Open questions listed
- **WHEN** the hook runs for a chief session and allowed repos have open `question` issues, plus one in a denied repo
- **THEN** an `open questions` section lists one `o/r#n [question] title` line per allowed issue and none for the denied repo

#### Scenario: Ordinary session
- **WHEN** the hook runs with no `agent_type` and no `DNW_TEAM_ROLE`
- **THEN** it prints nothing and exits 0

#### Scenario: Board unavailable
- **WHEN** `gh` fails or takes longer than 4 seconds
- **THEN** the context says `board unavailable` and the other sections are still present

#### Scenario: No team config
- **WHEN** the chief hook runs and `config.json` is missing
- **THEN** the context says the team config is missing and names `examples/team/`


#### Scenario: Default branch heads listed
- **WHEN** the hook runs for a chief session with `allow_topic` set and an in-scope repo whose head is readable and another whose head is not
- **THEN** a `default branch heads` section lists `owner/repo  <40-hex sha>` for the first and `owner/repo  unavailable (...)` for the second

#### Scenario: Chief reads a file from GitHub
- **WHEN** the chief runs `gh api repos/o/app/contents/README.md -H 'Accept: application/vnd.github.raw'`
- **THEN** the write guard prints nothing and the call is not denied

#### Scenario: Chief cannot write through gh api
- **WHEN** the chief runs `gh api repos/o/app/issues -X PATCH`, `gh api repos/o/app/issues -f title=x` or `gh api graphql -f query='...'`
- **THEN** the write guard denies the call with a reason

