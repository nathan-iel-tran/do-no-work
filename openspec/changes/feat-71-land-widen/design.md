## Path classes

`land.sh check` and `land.sh classify` put every changed path and renamed-from path in the first class that matches, in this order. Paths are lowercased. The guard and sensitive lists, the policy's `human_floor` and `owner_only` match at any depth after one leading dot per segment is stripped. Test, lockfile, workflow and installed-path detection use the lowercased path without dot stripping.

| # | Class | Matches | Result |
|---|---|---|---|
| 1 | guard | built-in guard list, policy `human_floor` | owner merge, tests included |
| 2 | workflow | anything under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name | owner merge |
| 3 | sensitive | built-in sensitive list, policy `owner_only`; beats test classification, so a test directory or a `*.test.*` name never lands one | owner merge |
| 4 | lockfile | file name is `package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, `go.sum`, `cargo.lock`, `uv.lock`, `poetry.lock`, `pipfile.lock`, `pdm.lock`, `gemfile.lock`, `composer.lock`, `packages.lock.json`, `flake.lock`, `mix.lock` or `pubspec.lock`, wherever it sits, test directories included | owner merge |
| 5 | test | a path segment before the file name is `tests`, `test`, `__tests__`, `testdata`, `spec` or `e2e`; or the file name matches `*_test.*`, `*.test.*`, `*.spec.*`, `test_*.py`, `conftest.py`; never an installer-managed path (`bin/*`, `claude/rules.d/*`, `claude/commands/*` at any depth) | landable |
| 6 | allow | built-in allowlist (unchanged) or policy `land_allow`, matched from the root without dot stripping (unchanged) | landable |
| 7 | other | anything else, installer-managed paths that are not allowlisted included | owner merge |

Test matching uses whole segments and the file name only, so `src/my_test.d/app.go` is not a test.

### Built-in guard list (beats everything)
`claude/hooks/*`, `claude/rules.d/*`, `claude/commands/*`, `githooks/*`, `git-hooks/*`, `husky/*`, `pre-commit-config.yaml`, `lefthook.yml`, `lefthook.yaml`, `settings.json`, `settings.local.json`, `settings.example.json`, `managed-settings*`, `*-guard*`, `*_guard*`, `*guardrail*`, `*-gate*`, `*_gate*`, `*review-pass*`, `*review-policy*`, `*claude-review*`, `*pr-size*`, `skills/land/*`, `github/workflows/review.yml`, `codeowners`, `github/rulesets/*`, `github/settings.yml`, `*gitleaks*`, `*sandbox*`.

This covers every entry in `claude-review`'s default `human_floor`, plus the merge gate itself.

### Built-in sensitive list (beats test classification)
Auth and secret handling: `auth/*`, `*auth.*`, `*auth_*`, `*auth-*`, `*-auth*`, `*_auth*`, `*oauth*`, `*login*`, `*secret*`, `*credential*`, `*password*`, `*passwd*`, `*token*`, `*session*`, `*jwt*`, `*crypto*`, `*encrypt*`, `*keychain*`, `*keyring*`, `*apikey*`, `*api-key*`, `*api_key*`, `*admin-key*`, `env`, `envrc`, `env.*`, `*.pem`, `*.key`, `*.p12`, `*id_rsa*`.
Runner host config: `*runner*compose*`, `*compose*runner*`, `*runner*setup*`, `*setup*runner*`, `*.plist`, `launchd/*`, `launchagents/*`, `launchdaemons/*`, `systemd/*`, `*.service`, `*.timer`, `*.socket`.

The list over-matches on purpose: an over-match is an owner merge, never a silent landing. A repo cannot remove a built-in entry.

### Lockfiles
Every lockfile is owner merge. There is no audit check path: a check run name cannot prove who created it or which workflow run produced it, so no signal short of the owner is trusted for a dependency change.

### Installed trees
`claude/rules.d` and `claude/commands` are guard paths. `bin/*` is installed by the installers but is not blanket guard: `bin/pr-size` is guard through the `human_floor` of this repo's policy, which stays `bin/pr-size`. Instead `land.sh` never classifies an installer-managed path as a test, so a test-named file under `bin/` is class other (owner merge unless a repo's `land_allow` lists it) rather than a landable test.

## Workflows
Workflow files, local actions and `action.yml` / `action.yaml` anywhere are owner merge. The workflow diff check drafted earlier (a Python line checker) was dropped: review found it cannot see step-level `env`, trigger context, disabled tests or fork-network shas, so a mechanical check cannot make workflow edits safe to land.

## CI agreement
- `land.sh` treats the policy's `human_floor` as guard, and its built-in guard list covers `claude-review`'s default `human_floor`.
- `policy-merge.jq` accepts `land_allow`, `owner_only`, `owner_only_branches` and `first_party_owners` as arrays of strings and drops them from the merged policy. Without this, a repo policy with `land` keys makes `claude-review` error on every PR. `land.sh` ignores `first_party_owners`.

## Fail-closed summary
Policy unreadable or a list key that is not an array of strings: refused. File list short or capped: owner merge. Any lockfile, workflow, action file, sensitive or guard path: owner merge.
