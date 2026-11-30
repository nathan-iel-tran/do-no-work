## ADDED Requirements

### Requirement: Review pin bump
`review-pin-bump [--ref <ref>] [--dry-run] [--repos owner/a,owner/b | owner/repo...]` SHALL bump the pinned `claude-review` reusable-workflow SHA in each repo's `.github/workflows/review.yml` by PR. The repo list SHALL come from the arguments, else `--repos`, else `FLEET_FILE`, else `~/.config/do-no-work/fleet.txt`. The target SHALL be `--ref` (default `HEAD`) of `BOOTSTRAP_REVIEW_SRC` (default `nathan-iel-tran/do-no-work`) resolved to a 40-hex SHA. It SHALL read the file body only with the `application/vnd.github.raw` media type and the blob sha from a metadata call. It SHALL rewrite only the SHA on the `uses:` line, that line's trailing comment (set to `# do-no-work <short>`), the `tools-ref` SHA and, when the owner differs but the repo name equals the source's, the owner on the `uses:` line (`owner-fixed`); everything else SHALL stay byte-identical. It SHALL continue past a failing repo, print one `column -t` row per repo (repo, from, to, result, pr), and exit non-zero when any repo failed.

#### Scenario: Bump
- **WHEN** a caller pins an older SHA in both places
- **THEN** a branch `NO-TICKET-review-pin-<short>` is created, `review.yml` is PUT with the blob sha and a PR with the fleet template sections is opened, and no other file is written

#### Scenario: Already current
- **WHEN** both SHAs equal the target
- **THEN** the result is `ok(current)` and nothing is written

#### Scenario: Lockstep mismatch
- **WHEN** the `uses:` SHA and the `tools-ref` SHA differ
- **THEN** the repo fails with `lockstep` and nothing is written

#### Scenario: Missing or local caller
- **WHEN** the repo has no `review.yml`
- **THEN** the result is `skip(no-caller)`
- **AND** when the caller uses a local `./` workflow the result is `skip(local)`

#### Scenario: Empty body refused
- **WHEN** the raw read returns an empty body
- **THEN** the repo fails and no write is made

#### Scenario: Diff guard
- **WHEN** the new content has a different line count, or differs on a line other than the pin lines
- **THEN** the repo fails and no write is made

#### Scenario: Half-bump refused
- **WHEN** after the rewrite the `uses:` SHA and the `tools-ref` SHA are not both the target (for example the `uses:` line has an unrecognised trailing token)
- **THEN** the repo fails with `lockstep-after` and no write is made

#### Scenario: CRLF caller
- **WHEN** the caller contains carriage returns
- **THEN** the repo fails with `crlf` and no write is made

#### Scenario: Reads never mix stderr into the body
- **WHEN** `gh` prints a warning on stderr while reading the caller
- **THEN** the warning is not part of the written content

#### Scenario: Label lookup failure
- **WHEN** listing the repo's labels fails
- **THEN** the repo fails and no PR is created, rather than assuming the label is absent

#### Scenario: Inaccessible repo
- **WHEN** the repo cannot be read
- **THEN** it fails and is not reported as `skip(no-caller)`

#### Scenario: Renamed owner
- **WHEN** the `uses:` owner differs and the repo name equals the source's
- **THEN** the owner is rewritten and the result is `owner-fixed`

#### Scenario: Skip-changelog label
- **WHEN** the repo has a `skip-changelog` label
- **THEN** the PR create call carries `--label skip-changelog`, and otherwise it does not

#### Scenario: Existing PR
- **WHEN** the deterministic branch's PR exists and its file is current
- **THEN** the result is `pr-open`; when stale the file on that branch is updated
- **AND** other open `NO-TICKET-review-pin-*` PRs for a different short are reported as `stale-pr=<url>` and left open

#### Scenario: Dry run
- **WHEN** `--dry-run` is given
- **THEN** the planned mutating calls and the line diff are printed and no mutating call is made

#### Scenario: Raw reads only
- **WHEN** any `bin/*` script reads contents-API file bodies via `.content` or `base64 -d` without the raw media type
- **THEN** the static test fails
