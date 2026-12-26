## Path classes

`land.sh check` and `land.sh classify` put every changed path and renamed-from path in the first class that matches, in this order. Paths are lowercased. The guard and sensitive lists, the policy's `human_floor` and `owner_only` match at any depth after one leading dot per segment is stripped (the existing `owner_only` matching). Test, lockfile and workflow detection use the lowercased path without dot stripping.

| # | Class | Matches | Result |
|---|---|---|---|
| 1 | guard | built-in guard list, policy `human_floor` | owner merge, tests included |
| 2 | test | a path segment before the file name is `tests`, `test`, `__tests__`, `testdata`, `spec` or `e2e`; or the file name matches `*_test.*`, `*.test.*`, `*.spec.*`, `test_*.py`, `conftest.py` | landable |
| 3 | sensitive | built-in sensitive list, policy `owner_only` | owner merge |
| 4 | lockfile | file name is `uv.lock`, `package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `go.sum`, `cargo.lock`, `poetry.lock`, `gemfile.lock` or `composer.lock` | landable when an audit check succeeded on the head, else owner merge |
| 5 | workflow | `.github/workflows/<name>.yml` or `.yaml`, no deeper directory | landable when the workflow diff check passes, else owner merge |
| 6 | allow | built-in allowlist (unchanged) or policy `land_allow`, matched from the root without dot stripping (unchanged) | landable |
| 7 | other | anything else | owner merge |

Test matching uses whole segments and the file name only, so `src/my_test.d/app.go` is not a test.

### Built-in guard list (beats tests)
`claude/hooks/*`, `githooks/*`, `git-hooks/*`, `husky/*`, `pre-commit-config.yaml`, `lefthook.yml`, `lefthook.yaml`, `settings.json`, `settings.local.json`, `settings.example.json`, `managed-settings*`, `*-guard*`, `*_guard*`, `*guardrail*`, `*-gate*`, `*_gate*`, `*review-pass*`, `*review-policy*`, `*claude-review*`, `*pr-size*`, `skills/land/*`, `github/workflows/review.yml`, `codeowners`, `github/rulesets/*`, `github/settings.yml`, `*gitleaks*`, `*sandbox*`.

This covers every entry in `claude-review`'s default `human_floor` (the review workflow and scripts, the caller example, the guard hooks, the deny rules), plus the merge gate itself (`skills/land/`, `review-pass`, `pr-size`). It is a denylist on top of the allowlist: a path it misses still has to be on an allowlist or be a test to land.

### Built-in sensitive list (tests exempt)
Auth and secret handling: `auth/*`, `*auth.*`, `*auth_*`, `*auth-*`, `*-auth*`, `*_auth*`, `*oauth*`, `*login*`, `*secret*`, `*credential*`, `*password*`, `*passwd*`, `*token*`, `*session*`, `*jwt*`, `*crypto*`, `*encrypt*`, `*keychain*`, `*keyring*`, `*apikey*`, `*api-key*`, `*api_key*`, `*admin-key*`, `env`, `env.*`, `*.pem`, `*.key`, `*.p12`, `*id_rsa*`.
Runner host config: `*runner*compose*`, `*compose*runner*`, `*runner*setup*`, `*setup*runner*`, `*.plist`, `launchd/*`, `launchagents/*`, `launchdaemons/*`, `systemd/*`, `*.service`, `*.timer`, `*.socket`.

The list over-matches on purpose (`tokenizer.go`, `session_view.tsx`): an over-match is an owner merge, never a silent landing. A repo cannot remove a built-in entry.

### Lockfile audit
A lockfile is landable only when the head carries a check whose conclusion is `SUCCESS` and whose name (or status context) is one of the policy's `audit_checks`, or, when the policy has no `audit_checks`, whose name matches `audit|vuln|osv|dependency-review` case-insensitively. A skipped audit does not count.

## Workflow diff check

`land.sh` runs it for each class-5 path. Inputs: the file's entry from `pulls/<n>/files` (status, additions, deletions, patch), the file at the merge base (`compare/<base>...<head>` `merge_base_commit.sha`) and at the head sha, read raw through the contents API, the repo owner and the policy's `first_party_owners`. It prints one reason per failure. Exit 0 means pass; any other exit, a missing `python3` or any `gh` failure is a fail. Failing means owner merge with the reasons.

1. **Status.** `added` (base treated as empty) and `modified` only. `removed`, `renamed`, `copied`, `changed` and anything else fail.
2. **Patch integrity.** The patch must be present and start with a hunk header. Each line is a hunk header, context (` `), removal (`-`), addition (`+`) or `\ No newline at end of file`; any other line fails. Hunk counts must match their headers, context and removed lines must equal the base file at their line numbers, context and added lines must equal the head file, and the totals must equal the entry's additions and deletions. A carriage return anywhere fails. This catches a truncated patch and a wrong merge base.
3. **YAML subset.** Both file versions are scanned line by line. A line is blank, a comment, block-scalar content (lines after a value of `|` or `>` with optional indicators, while blank or indented deeper than the key's column), or structural. On structural lines, after stripping quoted scalars (a quote opens one only at a token start) and comments, the check fails on: an anchor (`&name`), alias (`*name`) or merge key (`<<`) at a token start, a tag (`!` at a token start), an explicit key (`?` at the content start), a `%` directive, a document marker other than `---` on line 1, unbalanced flow brackets, an unclosed quote, `\x`, `\u` or `\U` inside a double-quoted scalar, or a tab in the indentation. Workflows that need these features stay owner merge.
4. **Ancestors.** For each changed line (added lines in the head file, removed lines in the base file) the check collects the line itself and its ancestors: for block-scalar content, first its opening key line; then repeatedly the nearest earlier structural line with smaller indentation. For a `- ` sequence item, a same-indent key line with an empty value above its sibling items is its parent (YAML allows `runs-on:` followed by `- label` at the same indent).
5. **Protected tokens.** The check fails when the changed line or any of its ancestors contains, case-insensitively, `permissions`, `secrets`, `token`, `runs-on`, `pull_request_target`, `workflow_run`, `self-hosted` or `environment`. The last three go beyond the owner's list: a `self-hosted` label in a matrix changes the runner without touching `runs-on`, `github.token` grants the job token without the word `secrets`, and a deployment `environment` exposes environment secrets.
6. **Matrix that picks the runner.** A changed line under a job's `strategy:` fails when that job's `runs-on` (head or base) is an expression or a block value.
7. **Expressions.** A changed line fails when it has `${{` without a later `}}` or `}}` without an earlier `${{` (an expression split across lines), or an expression containing `[`, `format(`, `join(`, `tojson(` or `fromjson(` (a secret or context name built at run time).
8. **Non-ASCII.** A changed line with a non-ASCII character fails.
9. **`uses:`.** An added line that starts (after indentation and an optional `- `) with `uses`, optionally quoted, then `:` must have a value, after stripping a trailing comment and matching quotes, of `owner/repo[/path]@<40 hex>` with no `..`. Anything else fails: a tag or branch ref, a short sha, `docker://`, a local `./` action or reusable workflow, an expression, a block scalar. The owner is first-party when it is `actions`, `github`, the repo's owner or in `first_party_owners`. A third-party `owner/repo[/path]` passes only when the same id appears in a removed `uses:` line of the same file (a re-pin). An added line with `uses` followed by an optional quote and `:` anywhere else (a flow mapping, a second key on the line) fails.

### What the check does not see
A new `run:` step can read a secret that job- or workflow-level `env` already exposes, without any changed line naming it. A first-party reusable workflow at a new pinned sha can contain anything its caller's permissions allow. Both stay with the fresh full-diff reviewer; `SKILL.md`'s reviewer brief for a workflow PR names them.

## CI agreement
`claude-review` keeps its tiers: a workflow file is `t2`, so CI labels the PR `needs-human`, and `land` already answers `NEEDS-REVIEW` on `needs-human` and needs a fresh full-diff verdict on the head. The two meet where they must:
- `land.sh` treats the policy's `human_floor` as guard (owner merge, tests included), and its built-in guard list covers `claude-review`'s default `human_floor`. Anything CI says no AI review may approve, `land` refuses to land.
- `policy-merge.jq` accepts `land_allow`, `owner_only`, `owner_only_branches`, `audit_checks` and `first_party_owners` as arrays of strings and drops them from the merged policy. Without this, a repo policy with `land` keys makes `claude-review` error on every PR.

## Fail-closed summary
Policy unreadable: refused (unchanged). File list short or capped: owner merge (unchanged). Workflow patch missing, base or head unreadable, merge base unreadable, `python3` missing, checker crash or non-zero exit: owner merge. Lockfile with no matching successful audit check: owner merge. `audit_checks` or `first_party_owners` that is not an array of strings: refused (policy parse failure).
