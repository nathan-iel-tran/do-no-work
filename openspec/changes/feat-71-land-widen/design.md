## Path classes

`land.sh check` and `land.sh classify` put every changed path and renamed-from path in the first class that matches, in this order. Paths are lowercased. The guard and sensitive lists, the policy's `human_floor` and `owner_only` match at any depth after one leading dot per segment is stripped. Test, lockfile, workflow and installed-path detection use the lowercased path without dot stripping.

| # | Class | Matches | Result |
|---|---|---|---|
| 1 | guard | built-in guard list, policy `human_floor` | owner merge, tests included |
| 2 | workflow | anything under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name | owner merge |
| 3 | sensitive | built-in sensitive list, policy `owner_only`; beats test classification, so a test directory or a `*.test.*` name never lands one | owner merge |
| 4 | lockfile | file name is `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `bun.lockb`, `go.sum`, `packages.lock.json`, `package.resolved`, or ends in `.lock` or `.lockfile` (so `yarn.lock`, `bun.lock`, `Cargo.lock`, `uv.lock`, `poetry.lock`, `Pipfile.lock`, `pdm.lock`, `Gemfile.lock`, `composer.lock`, `flake.lock`, `mix.lock`, `pubspec.lock`, `deno.lock`, `Podfile.lock`, `gradle.lockfile`), wherever it sits, test directories included | owner merge |
| 5 | test | an allowlist that fails closed, see below | landable |
| 6 | allow | built-in allowlist (unchanged) or policy `land_allow`, matched from the root without dot stripping (unchanged) | landable |
| 7 | other | anything else, installer-managed paths that are not allowlisted included | owner merge |

### Test class (allowlist, fails closed)
A path is a test only when all of these hold:
1. It is not under an installed or agent-config tree: no directory segment is `.claude`, `claude`, `bin` or `drive`, at any depth.
2. Its file name is not a manifest or lockfile name (`package.json`, `Cargo.toml`, `go.mod`, `go.work`, `pyproject.toml`, `setup.py`, `setup.cfg`, `Gemfile`, `Pipfile`, `pom.xml`, `build.gradle*`, `Makefile`, `Dockerfile*`, `tsconfig*.json`, `requirements*.txt`, `package.resolved`, `*.lock`, `*.lockfile`).
3. Its extension is a code extension: `go py rs ts tsx js jsx mjs cjs sh bash rb java kt swift c h cpp`.
4. Its file name matches `*_test.*`, `test_*.*`, `*.test.*` or `*.spec.*`, or a directory segment before the file name is `test`, `tests`, `spec` or `e2e`.

Anything else under a test directory (`.tf`, `.yaml`, `.yml`, `.json`, `.md`, `.toml`, and so on) is not a test and falls to the allow and other rules. Test matching uses whole segments and the file name only, so `src/my_test.d/app.go` is not a test. `__tests__`, `testdata` and `conftest.py` are no longer test markers on their own. The sensitive list is checked first, so it wins over every test rule; it also covers `*id_ed25519*`, `*id_ecdsa*`, `*id_dsa*`, `*.pfx`, `*.jks`, `*.keystore`, `*.p12`, `netrc`, `npmrc`, `pypirc` and `pgpass`.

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
`claude/rules.d` and `claude/commands` are guard paths. `bin/*` is installed by the installers but is not blanket guard: `bin/pr-size` is guard through the `human_floor` of this repo's policy, which stays `bin/pr-size`. Instead no path under `.claude/`, `claude/`, `bin/` or `drive/` is ever a test, so a test-named file there is class other (owner merge unless a repo's `land_allow` lists it) or allow (for example `claude/skills/`), never a landable test by name.

## Workflows
Workflow files, local actions and `action.yml` / `action.yaml` anywhere are owner merge. The workflow diff check drafted earlier (a Python line checker) was dropped: review found it cannot see step-level `env`, trigger context, disabled tests or fork-network shas, so a mechanical check cannot make workflow edits safe to land.

## CI agreement
- `land.sh` treats the policy's `human_floor` as guard, and its built-in guard list covers `claude-review`'s default `human_floor`.
- `policy-merge.jq` accepts `land_allow`, `owner_only`, `owner_only_branches` and `first_party_owners` as arrays of strings and drops them from the merged policy. Without this, a repo policy with `land` keys makes `claude-review` error on every PR. `land.sh` ignores `first_party_owners`.

## Fail-closed summary
Policy unreadable or a list key that is not an array of strings: refused. File list short or capped: owner merge. Any lockfile, workflow, action file, sensitive or guard path: owner merge.
