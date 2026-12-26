## Path classes

`land.sh check` and `land.sh classify` put every changed path and renamed-from path in the first class that matches, in this order. Paths are lowercased. The guard and sensitive lists, the policy's `human_floor` and `owner_only` match at any depth after one leading dot per segment is stripped. Test, lockfile, workflow and installed-path detection use the lowercased path without dot stripping.

| # | Class | Matches | Result |
|---|---|---|---|
| 1 | guard | built-in guard list, policy `human_floor` | owner merge, tests included |
| 2 | workflow | anything under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name | owner merge |
| 3 | sensitive | built-in sensitive list, policy `owner_only`; beats test classification, so a test directory or a `*.test.*` name never lands one | owner merge |
| 4 | lockfile | file name is `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `bun.lockb`, `go.sum`, `packages.lock.json`, `package.resolved`, ends in `.lock` or `.lockfile`, contains `.lock.` or `-lock.`, or is `go.work.sum` (so `yarn.lock`, `bun.lock`, `Cargo.lock`, `uv.lock`, `poetry.lock`, `Pipfile.lock`, `pdm.lock`, `Gemfile.lock`, `composer.lock`, `flake.lock`, `mix.lock`, `pubspec.lock`, `deno.lock`, `Podfile.lock`, `gradle.lockfile`), wherever it sits, test directories included | owner merge |
| 5 | test | an allowlist that fails closed, see below | landable |
| 6 | allow | built-in allowlist or policy `land_allow`, matched from the root without dot stripping. The match itself is unchanged; it now runs after the lockfile and test classes, so a lockfile or sensitive name inside an allowlisted directory is owner merge | landable |
| 7 | other | anything else, installer-managed paths that are not allowlisted included | owner merge |

### Test class (allowlist, fails closed)
Denylists of manifests, extensions and framework directories (`pages/`, `migrations/`, `routes/`, `dags/` and so on) were tried and each review found another bypass, so the test class names what it accepts and nothing else, and it takes two independent signals. A path is a test only when all of these hold:
1. Some directory segment is exactly `test`, `tests`, `__tests__`, `spec` or `e2e`.
2. Its basename matches exactly one of `*_test.go`, `*_test.sh`, `*_test.py`, `test_*.py`, `*_test.rs`, `*.test.ts`, `*.test.tsx`, `*.test.js`, `*.test.mjs`, `*.spec.ts`, `*.spec.js`.
3. It is not a dotfile.
4. It is not under `.claude/`, `claude/`, `bin/`, `drive/` or `.github/`, at any depth (installed and agent-config trees; this short list is fixed, not grown per framework).

The basename is matched in its original case, because Go and most test runners only treat an exact-case suffix as a test: `handler_TEST.go` compiles into the production binary and is class other. Every other comparison stays lowercase.

Neither signal alone is enough: a test name outside a test directory (`app/migrations/test_0042_drop_users.py`, `alembic/versions/abc_test.py`, `app/management/commands/test_purge.py`, `dags/test_export.py`, `docker-entrypoint.d/40-seed_test.sh`, `app/routes/api.test.ts`) is class other, and a non-test file in a test directory (`e2e/Package.swift`, `internal/test/helpers.go`, `infra/terraform/envs/test/main.tf`) is class other. App source and everything else lands only through the repo's own `land_allow` globs, which the owner writes, or the built-in allowlist (which already has `tests/*`). The sensitive and lockfile lists are a backstop checked before the test class, so a test-named file can never be a credential or lockfile. Sensitive additions: `*id_ed25519*`, `*id_ecdsa*`, `*id_dsa*`, `*.pfx`, `*.jks`, `*.keystore`, `netrc`, `npmrc`, `pypirc`, `pgpass`, `*.p8`, `*.gpg`, `*.asc`, `*.ppk`, `*kubeconfig*`, `*.env`, `env-*`, `env_*`, `ssh/*`, `authorized_keys*`, `known_hosts`, `*.tfvars`. Lockfile additions: `*.lock`, `*.lockfile`, `*.lock.*`, `*-lock.*`, `go.work.sum`, `package.resolved`.

### Spec relationship
`land-skill` is not yet in `openspec/specs/` (feat-69 is unarchived). feat-71 restates the feat-69 "Land check" requirement as MODIFIED so the archived spec holds one rule: allow-list match or class test lands; dot stripping applies to the guard, sensitive, `human_floor` and `owner_only` comparisons, not the allow comparison.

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
