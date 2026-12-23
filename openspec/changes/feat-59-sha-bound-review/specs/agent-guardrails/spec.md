## ADDED Requirements

### Requirement: Merge gate honours an independent review on do-no-work
For the repo `nathan-iel-tran/do-no-work` (compared case-insensitively), `gate-self-merge` SHALL answer `allow` for a PR that carries `REVIEWED` even when a check is failing or pending, provided all of these hold:
- the PR has at least one check;
- the command names the PR by a literal number, and its `gh pr merge` segment (the text up to the next `;`, `&`, `|` or newline) has exactly one `--match-head-commit`, as `<sha>` or `=<sha>`, naming the PR's current full head sha, and no `--auto`; `-R` is read from that segment only;
- the newest `independent-review` status in `gh api repos/<repo>/commits/<head>/statuses` is `success` and was created by a user (`creator.type` `User`) whose login equals the login `gh api user` returns at check time;
- the PR's base branch is `main` and the required status check contexts in `gh api repos/<repo>/rules/branches/main` are non-empty;
- each required context has a finished check on the PR whose conclusion is `success`, `skipped` or `neutral`.

A non-required check that is red or pending SHALL NOT cause an ask. If any `gh` or `jq` call on this path fails, the answer SHALL be the ask the existing rules give. For any other repo, behaviour SHALL be unchanged.

#### Scenario: Needs-human PR reviewed independently
- **WHEN** PR 7 has `REVIEWED`, a red non-required `claude-review` check, green required checks, an owner-created `independent-review` success on its head, and the command ends `--match-head-commit <head>`
- **THEN** the answer is `allow` with the reason `PR #7 REVIEWED + independent review on <sha> + required checks green`

#### Scenario: Status not from the owner
- **WHEN** the newest `independent-review` status was created by a bot, an app or another user, or a later non-success status follows the owner's
- **THEN** the answer is `ask`

#### Scenario: Merge not pinned to the head
- **WHEN** the merge segment has no `--match-head-commit`, names another or abbreviated sha, repeats the flag, or has `--auto`
- **THEN** the answer is `ask`

#### Scenario: Status on a different sha
- **WHEN** the success status is on an earlier commit and the head has none
- **THEN** the answer is `ask` with the reason `failing check(s)`

#### Scenario: Required check red or pending
- **WHEN** a required context is failing, pending or has no check
- **THEN** the answer is `ask`

#### Scenario: No REVIEWED label
- **WHEN** the PR lacks `REVIEWED`, whatever its statuses
- **THEN** the answer is `ask` with `lacks REVIEWED label`

#### Scenario: Ruleset unreadable or base not main
- **WHEN** the ruleset call fails, lists no required contexts, or the PR targets another branch
- **THEN** the answer is `ask`

#### Scenario: Repo taken from a chained command
- **WHEN** the command is `echo -R nathan-iel-tran/do-no-work && gh pr merge 7` run in another repo
- **THEN** the repo is the one the working directory resolves to and the independent-review path does not apply

#### Scenario: PR given as URL or branch
- **WHEN** the PR is a URL or a branch ref
- **THEN** the independent-review path does not apply and the answer is `ask`

#### Scenario: Other repo
- **WHEN** the repo is `o/r` or `o/do-no-work` and a check is red
- **THEN** the answer is `ask` and no ruleset or status call is made

### Requirement: The merge gate sees global flags
`gate-self-merge` SHALL treat `gh pr <flags> merge` (for example `gh pr -R o/r merge 5` and `gh pr --repo=o/r merge 5`) as a `gh pr merge`, and the `gate-self-merge` entry in `claude/settings.example.json` SHALL use the filter `Bash(gh pr:*)` so the hook runs for it. A `gh pr` command that does not merge SHALL still make no decision.

#### Scenario: Flag before the subcommand
- **WHEN** the command is `gh pr -R o/r merge 5 --squash` and PR 5 of `o/r` is REVIEWED and green
- **THEN** the answer is `allow` and `gh` is called with `-R o/r`

#### Scenario: Not a merge
- **WHEN** the command is `gh pr view 5 --json mergeable`
- **THEN** the hook makes no decision

### Requirement: Direct commit-status writes ask
`autonomy-gate` SHALL answer `ask` with rule `status-write` for a Bash command, after its quotes and backslashes are removed, holding a `gh api` call whose path contains `statuses/` and which carries a write flag (`-f`, `-F`, `-X` with or without an attached value, `--field`, `--raw-field`, `--input`, `--method`). It SHALL do so only when the push-guard verdict would otherwise allow the command, so every deny and every other ask still wins. This is a tripwire for a careless call, not a boundary. A read such as `gh api repos/o/r/commits/<sha>/statuses` and `bin/review-pass` itself SHALL be left undecided.

#### Scenario: Hand-posted status
- **WHEN** the command is `gh api repos/o/r/statuses/<sha> -f state=success -f context=independent-review`
- **THEN** the answer is `ask`

#### Scenario: A deny still wins
- **WHEN** the command is `gh api repos/o/r/statuses/x -f a=b; git push origin HEAD:main`, or the same with `--no-verify`, or with a push in `less` mode
- **THEN** the answer is `deny`

#### Scenario: Quoted or attached form
- **WHEN** the command is `gh api repos/o/r/stat"uses"/x -f a=b` or `gh api repos/o/r/statuses/x -fstate=success`
- **THEN** the answer is `ask`

#### Scenario: Reading statuses
- **WHEN** the command is `gh api repos/o/r/commits/<sha>/statuses`
- **THEN** the hook makes no decision
