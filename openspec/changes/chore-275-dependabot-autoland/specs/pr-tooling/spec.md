## ADDED Requirements

### Requirement: Scheduled Dependabot landing
`bin/team-deps` SHALL, once per run, list the open PRs authored by `app/dependabot` in every repo of the team config's scope (`team_scope_repos`: its `allow_topic` under its `owners`, narrowed by `allow_repos`, never the engine repo) and run every `gh` call, `review-pass` and `land.sh` call as the login of the calling environment; it SHALL need no other token and no `lander.json`. It SHALL review a PR only when every commit is verified by GitHub, authored by `dependabot[bot]` and committed by `dependabot[bot]` or `web-flow`, and every updated dependency named in its body (`Updates \`x\` from A to B` or `Bumps [x](url) from A to B`) is a semver patch or minor bump (same major, not a `0.x` minor, not a downgrade; a major, prerelease, commit hash or unparsable version is skipped with its reason), the head commit is at least 3 days old (the head commit date stands in for the release date, which GitHub does not give reliably, and Dependabot renews it whenever it rewrites the PR), and `land.sh check` asks for a review (NEEDS-REVIEW), which means every check is green and the tier is auto. It SHALL then run a fresh `claude -p --agent reviewer` pass (the card's Opus, no tools) over the fenced full diff of the exact head, and save the reply byte for byte to `~/.claude/verdicts/<repo>-<pr>-<sha7>.md` only when it ends with `Review scope: full`, `Reviewed head: <head>` and `VERDICT: PASS` or `VERDICT: BLOCK`. On a PASS it SHALL run `land.sh check <repo> <pr> --verdict <file> --reviewer <id>` and act only when that exits 0 and its last line is `READY <reviewed head>`. It SHALL then execute the `run:` lines that check printed, each as its own call and only when it equals one of `review-pass <repo> <pr> <head> <file> <id>`, `gh pr edit <pr> -R <repo> --add-label REVIEWED`, `gh pr merge <pr> -R <repo> [--squash] --match-head-commit <reviewed head>` or `bash <land.sh> after <repo> <pr>`, with exactly one merge line, and SHALL stop at the first call that fails. A PASS verdict already saved for the head SHALL be landed the same way on a later run without a new review. A BLOCK SHALL leave one PR comment with the reply and, when that comment fails, no verdict file; a reply that is not a full verdict SHALL fail the run and save and comment nothing; and a head with a BLOCK verdict file SHALL NOT be reviewed again. `--dry-run` SHALL run every read and print what it would review or run, without a `claude` run, comment, verdict file, label, merge or `review-pass`.

#### Scenario: Patch bump, old enough, green
- **WHEN** a Dependabot PR bumps one dependency from 2.91.11 to 2.91.12, its head commit is 4 days old, `land.sh check` prints NEEDS-REVIEW and later READY for the reviewed head with the PASS verdict
- **THEN** the reviewer runs on the exact head, a PASS verdict is saved, the REVIEWED label and the merge pinned to that head run as separate calls, and `land.sh after` runs last

#### Scenario: Not READY
- **WHEN** `land.sh check` with the verdict prints anything but READY for the reviewed head
- **THEN** no label and no merge run and the line is logged

#### Scenario: A printed command team-deps does not run
- **WHEN** the READY output holds a `run:` line that is not one of the four forms for this repo, PR and head, or not exactly one merge
- **THEN** nothing runs and the run exits 1

#### Scenario: A run line fails
- **WHEN** the label, the merge or `review-pass` fails
- **THEN** the later lines do not run and the run exits 1

#### Scenario: Skipped
- **WHEN** the bump is a major version, the version cannot be parsed, the head commit is under 3 days old, a check is red or pending, or the PR needs an owner card
- **THEN** no reviewer runs, nothing is written and the reason is logged

#### Scenario: BLOCK
- **WHEN** the reviewer ends with `VERDICT: BLOCK`
- **THEN** a PR comment carries the findings, nothing is labelled or merged, and the next run skips that head

#### Scenario: Head moved during the review
- **WHEN** the PR head differs from the reviewed head after the review
- **THEN** nothing is labelled or merged for it
