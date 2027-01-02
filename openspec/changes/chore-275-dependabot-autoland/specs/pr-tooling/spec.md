## ADDED Requirements

### Requirement: Scheduled Dependabot review
`bin/team-deps` SHALL, once per run, list the open PRs authored by `app/dependabot` in every in-scope repo of `lander.json` (its `owners` with the `topic`, plus `repos`, never the engine repo) and review a PR only when every updated dependency named in its body is a semver patch or minor bump (same major, not a `0.x` minor, not a downgrade; a major, prerelease, commit hash or unparsable version is skipped with its reason), the head commit is at least 3 days old (the head commit date stands in for the release date, which GitHub does not give reliably, and Dependabot renews it whenever it rewrites the PR), and `land.sh check` asks for a review (NEEDS-REVIEW), which means every check is green and the tier is auto. It SHALL then run a fresh `claude -p --agent reviewer` pass (the card's Opus, no tools) over the fenced full diff of the exact head, save the reply byte for byte to `~/.claude/verdicts/<repo>-<pr>-<sha7>.md`, and only when that file ends with `Review scope: full`, `Reviewed head: <head>` and `VERDICT: PASS` run `review-pass <repo> <pr> <head> <file> <id>`. It SHALL never label or merge. A BLOCK, or a reply that is not a verdict, SHALL leave one PR comment with the reply, and a head that already has a verdict file SHALL NOT be reviewed again. `--dry-run` SHALL run every check and print what it would do without a `claude` run, a comment, a verdict file or a `review-pass`.

#### Scenario: Patch bump, old enough, green
- **WHEN** a Dependabot PR bumps one dependency from 2.91.11 to 2.91.12, its head commit is 4 days old and `land.sh check` prints NEEDS-REVIEW
- **THEN** the reviewer runs on the exact head, a PASS verdict is saved and `review-pass` runs once

#### Scenario: Skipped
- **WHEN** the bump is a major version, the version cannot be parsed, the head commit is under 3 days old, a check is red or pending, or the PR needs an owner card
- **THEN** no reviewer runs, nothing is written and the reason is logged

#### Scenario: BLOCK
- **WHEN** the reviewer ends with `VERDICT: BLOCK`
- **THEN** a PR comment carries the findings, no `review-pass` runs, and the next run skips that head

#### Scenario: Head moved during the review
- **WHEN** the PR head differs from the reviewed head after the review
- **THEN** `review-pass` is not run for it
