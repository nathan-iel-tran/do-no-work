## Path classes

`land.sh check` and `land.sh classify` put every changed path and renamed-from path in the first class that matches, in this order. Paths are lowercased. The guard and sensitive lists, the policy's `human_floor` and `owner_only` match at any depth after one leading dot per segment is stripped. Test, lockfile and workflow detection use the lowercased path without dot stripping.

| # | Class | Matches | Result |
|---|---|---|---|
| 1 | guard | built-in guard list, policy `human_floor` | owner merge, tests and lockfiles included |
| 2 | workflow | anything under `.github/workflows/` or `.github/actions/`, whatever its name (a test-like name or a lockfile there is still a workflow path) | owner merge |
| 3 | test | a path segment before the file name is `tests`, `test`, `__tests__`, `testdata`, `spec` or `e2e`; or the file name matches `*_test.*`, `*.test.*`, `*.spec.*`, `test_*.py`, `conftest.py`; never a lockfile | landable |
| 4 | sensitive | built-in sensitive list, policy `owner_only` | owner merge |
| 5 | lockfile | file name is `uv.lock`, `package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `go.sum`, `cargo.lock`, `poetry.lock`, `gemfile.lock` or `composer.lock`, wherever it sits | landable only with a passing audit check run, else owner merge |
| 6 | allow | built-in allowlist (unchanged) or policy `land_allow`, matched from the root without dot stripping (unchanged) | landable |
| 7 | other | anything else | owner merge |

Test matching uses whole segments and the file name only, so `src/my_test.d/app.go` is not a test. A lockfile that is not a guard path is checked against the sensitive list, then is a lockfile even under a test directory.

### Built-in guard list (beats everything)
`claude/hooks/*`, `claude/rules.d/*`, `claude/commands/*`, `githooks/*`, `git-hooks/*`, `husky/*`, `pre-commit-config.yaml`, `lefthook.yml`, `lefthook.yaml`, `settings.json`, `settings.local.json`, `settings.example.json`, `managed-settings*`, `*-guard*`, `*_guard*`, `*guardrail*`, `*-gate*`, `*_gate*`, `*review-pass*`, `*review-policy*`, `*claude-review*`, `*pr-size*`, `skills/land/*`, `github/workflows/review.yml`, `codeowners`, `github/rulesets/*`, `github/settings.yml`, `*gitleaks*`, `*sandbox*`.

This covers every entry in `claude-review`'s default `human_floor`, plus the merge gate itself.

### Built-in sensitive list (tests exempt)
Auth and secret handling: `auth/*`, `*auth.*`, `*auth_*`, `*auth-*`, `*-auth*`, `*_auth*`, `*oauth*`, `*login*`, `*secret*`, `*credential*`, `*password*`, `*passwd*`, `*token*`, `*session*`, `*jwt*`, `*crypto*`, `*encrypt*`, `*keychain*`, `*keyring*`, `*apikey*`, `*api-key*`, `*api_key*`, `*admin-key*`, `env`, `envrc`, `env.*`, `*.pem`, `*.key`, `*.p12`, `*id_rsa*`.
Runner host config: `*runner*compose*`, `*compose*runner*`, `*runner*setup*`, `*setup*runner*`, `*.plist`, `launchd/*`, `launchagents/*`, `launchdaemons/*`, `systemd/*`, `*.service`, `*.timer`, `*.socket`.

The list over-matches on purpose: an over-match is an owner merge, never a silent landing. A repo cannot remove a built-in entry.

### Lockfile audit
A lockfile is landable only when the policy's `audit_checks` is a non-empty list and the head carries a check run, read from `commits/<sha>/check-runs`, that is `completed` with conclusion `success`, was created by the GitHub Actions app (app slug `github-actions`) and has a name in `audit_checks`. A commit status, a skipped or unfinished run, a run from another app, a name not in the list, a read failure, or no `audit_checks` at all is owner merge. Workflows are owner merge, so a PR cannot add the audit job itself. Accepted risk: a workflow on another branch with `checks: write` can post a check run under the same app, which needs a push token with the `workflow` scope; binding runs to a workflow run of this PR is future work.

Installed trees (`claude/rules.d`, `claude/commands`, and for this repo `bin/**` through its `human_floor`) are guard paths so a test-named file there cannot land.

## Workflows
Workflow files and local actions are owner merge, as before. The workflow diff check drafted earlier (a Python line checker) was dropped: review found it cannot see step-level `env`, trigger context, disabled tests or fork-network shas, so a mechanical check cannot make workflow edits safe to land.

## CI agreement
- `land.sh` treats the policy's `human_floor` as guard, and its built-in guard list covers `claude-review`'s default `human_floor`.
- `policy-merge.jq` accepts `land_allow`, `owner_only`, `owner_only_branches`, `audit_checks` and `first_party_owners` as arrays of strings and drops them from the merged policy. Without this, a repo policy with `land` keys makes `claude-review` error on every PR. `land.sh` ignores `first_party_owners`.

## Fail-closed summary
Policy unreadable or a list key that is not an array of strings: refused. File list short or capped: owner merge. Lockfile without a passing audit check run, or any check-runs read failure: owner merge.
