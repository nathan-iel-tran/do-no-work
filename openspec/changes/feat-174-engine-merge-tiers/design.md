## Context
`land.sh check` decides whether a PR is agent-mergeable from its file classes (`guard`, `sensitive`, `workflow`, `plain-workflow`, `build-config`, `test`, `allow`, `other`), the checks on the head, the CI `REVIEWED` label or a fresh reviewer verdict file. `review-policy.json` feeds it `owner_only`, `owner_only_branches`, `land_allow` and `human_floor`. The CI review (`claude-review.yml`) runs on Sonnet; the reviewer verdict that clears a merge comes from a fresh Opus full-diff review of the head.

## Decisions

### Files, not hunks
The path check stays file-based. Code whose change must stay with the owner moves into its own file (`bin/team-authority.sh`). Mixed files go to the stricter tier. Agent cards mix a prompt (auto) and a `tools` line (permission), so the tier is the stricter of the path tier and the surface tier.

### The permission surface is extracted, not judged
`scripts/security-surface.sh <tree>` prints one JSON object of sorted string sets from fixed places: `DEFAULT_TOOLS` in `bin/team-dispatch`; `DENY_RULES` and `_TEAM_HARD_DENY` in `bin/team-authority.sh`; `TEAM_HIDE_FILES`, `TEAM_HIDE_DIRS`, `_TEAM_GIT_NET_CMDS` and the `eng_*` defaults in `_TEAM_CFG_DEFAULTS` in `bin/team-lib.sh`; the token permissions literal in `_team_app_token`; `tools` and `disallowedTools` of every `claude/agents/*.md`; `permissions.allow`, `permissions.deny` and sandbox keys of `claude/settings.example.json`; every `permissions:` block in `.github/workflows/*.yml`; every host name in a fixed list of network-config keys. A place it cannot parse is an error, never an empty set. The judge job runs it on the base and the head; any difference is `surface=changed`.

### Judge isolation
- Trigger `pull_request` (never `pull_request_target`), same-repo PRs only, `permissions: {}` at the top.
- Job 1 (`prepare`, `contents: read`): check out the head without credentials, check out the trusted tools from the default branch, write `diff.txt` (`git diff --no-color --no-ext-diff --no-textconv origin/<base>...HEAD`), the base and head surfaces and their difference. No PR title, body or commit message is read or written. Upload as an artifact.
- Job 2 (`judge`, `contents: read`): download the artifact into an empty directory that holds only `diff.txt`, `surface-diff.json` and `policy.json` copied from the trusted checkout; run `claude-code-action` with `--model ${{ vars.SECURITY_JUDGE_MODEL }}`, `--allowedTools Read`, `--disallowedTools Bash,Edit,Write,NotebookEdit,WebFetch,WebSearch,Glob,Grep`, `--setting-sources user`, `blockReadsOutsideWorkingDirectories`, and a `--json-schema` verdict. The prompt is `.github/security-judge/judge.md` from the trusted checkout.
- Job 3 (`verdict`, `statuses: write`, `pull-requests: write`): runs the trusted `scripts/security-judge-verdict.sh` on the structured output. It refuses a missing or invalid verdict, an unset model variable, or a model variable containing the builders' family name (`sonnet`). It posts the commit status `security-judge` on the head with description `verdict=<PASS|CONCERN|CATASTROPHIC> surface=<changed|unchanged> policy=<sha12>` and state `success`, except `failure` for `CATASTROPHIC` or any refusal. On `CATASTROPHIC` it adds `needs-human` and DMs the owner one line through the existing Discord path.

### Verdict schema
`{"verdict":"PASS|CONCERN|CATASTROPHIC","catastrophic":[{"id":<policy id>,"path":"...","evidence":"..."}],"concerns":[{"path":"...","note":"..."}]}`. `CATASTROPHIC` requires at least one entry whose `id` is in the policy list; `PASS` requires both lists empty. A mismatch is a refusal.

### How land.sh reads the second vote
`land.sh check` reads the `security-judge` statuses on the head, takes the newest, and accepts it only when its creator is `github-actions[bot]`, its description matches the fixed pattern, and the PR changes no `.github/workflows/*` file (so the workflows that ran are the default branch's). The verdict file from the fresh Opus reviewer stays required as today.

### Tier order
floor > workflow, sensitive, guard (unchanged) > permission > auto > today's allow and test classes. Any floor file makes the PR owner-merge. `owner_only_branches` stays as today.

### Drift threshold
Zero tolerance for growth in network hosts, token or App permissions, workflow write permissions, and for any removal from deny lists or hide lists. Tool allowlists (`DEFAULT_TOOLS`, agent `tools`, `permissions.allow`) may grow by at most 3 entries in total, or 10% of the baseline count if that is smaller, before the owner is flagged. The weekly job opens or updates one issue labelled `needs-human` and DMs the owner one line; it never edits the baseline. The owner refreshes the baseline by a floor PR.

### DM after a permission-tier merge
`land.sh after` sends `do-no-work #<n> auto-merged (permission tier: <up to 3 paths>). Revert: gh pr revert <n> -R <repo>` through `~/.claude/hooks/claude-notify.sh --message`. A failed DM is printed and makes `after` exit non-zero, but never undoes the merge.

## Risks
- A Fable-class model may need a different credential than `CLAUDE_CODE_OAUTH_TOKEN`; until the owner confirms, the judge fails closed.
- The extractor reads fixed variable names; a refactor that renames one makes the extractor error, which fails the judge closed, which is the intended failure.
- Every merge to `team-lib.sh` or `team-dispatch` sends a DM until the sandbox code moves into its own file.
