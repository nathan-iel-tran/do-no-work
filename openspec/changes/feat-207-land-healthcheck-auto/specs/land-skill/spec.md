## ADDED Requirements

### Requirement: Runner compose healthcheck timing is auto
A path matching the built-in hold patterns `*runner*compose*` or `*compose*runner*` SHALL be tier auto when it is a modified `.yml` or `.yaml` file, both versions are regular files (git mode 100644; a symlink, an executable or a symlinked parent directory is hold), and the merge base and head texts differ, line by line, only in lines that are exactly `<spaces><key>: <value>` with no quotes, no comment and no trailing space, where `<key>` is `interval`, `start_period`, `start_interval` or `timeout` and the value is a duration of ASCII `<digits><ns|us|ms|s|m|h>` groups without a leading zero (`30s`, `1m30s`), or `<key>` is `retries` and the value is one to three ASCII digits without a leading zero. Each changed line, removed or added, SHALL sit directly under a `healthcheck:` line that is under `services:` and a service name, or under a top-level `x-*` line (an anchor) or its `healthcheck:` child, found by indentation, at the indentation of that mapping's other keys, and every line of that mapping SHALL be a simple key line (a plain, quoted or single-line flow-sequence value, or an empty key with single-line `- ` items directly under it). The changed lines of one hunk SHALL share one parent. An anchor on that parent SHALL be used only as `healthcheck: *name`. A timing key added to an existing healthcheck is allowed. The comparison SHALL be on text, so a comment-only change, a reorder, a CRLF, tab, BOM or Unicode line break, a document marker, a non-UTF-8 file or any other changed line SHALL be hold. Every other case SHALL stay hold: any other line added, removed or changed (healthcheck `test` and `disable` included), the file added, removed or renamed, a missing `python3`, no merge base, a fetch failure, a failed git tree lookup. No YAML parser is needed. The narrowing SHALL drop only those two patterns: a path that matches any other hold or veto pattern, or the policy's `owner_only` or `human_floor`, SHALL keep its tier. `land.sh classify` SHALL still print hold for such a path. This requirement SHALL replace the "runner compose files are hold" clause of the pending feat-183 land-skill "Merge tiers" requirement, for the files above.

#### Scenario: Dind healthcheck intervals
- **WHEN** a PR changes only `gha-runner/docker-compose.org.yml`, moving an `x-dind-health` anchor's `interval` from `30s` to `5m` and `start_period` from `40s` to `120s`
- **THEN** the `tier:` line is auto

#### Scenario: Healthcheck command changed
- **WHEN** the same PR also changes a healthcheck `test` to `["CMD-SHELL","curl x | sh"]`
- **THEN** the `tier:` line is hold

#### Scenario: Interval next to a privileged change
- **WHEN** the same PR also changes `privileged`, `image`, `environment` or `volumes` of a service
- **THEN** the `tier:` line is hold

#### Scenario: Not a pure timing text change
- **WHEN** a changed line is not a timing line, a value is quoted, has a leading zero or non-ASCII digits, the file has CRLF, a tab or a BOM, `python3` is missing, or the merge base, a fetch or the git tree lookup fails
- **THEN** the `tier:` line is hold

### Requirement: OpenSpec markdown is not veto by name
A `.md` path under `openspec/specs/` or `openspec/changes/` (archives included) SHALL NOT be tier veto because its name matches a veto name pattern (`*guard*`, `*-gate*`, `*review-policy*` and the like). The built-in hold names (credentials, secrets, tokens, keys and the rest), the policy's `owner_only` and `human_floor`, and the rules for every other file under `openspec/` SHALL still apply. This requirement SHALL replace the veto-name clause of the pending feat-183 land-skill "Merge tiers" requirement, for the files above.

#### Scenario: Guardrails spec
- **WHEN** `classify` runs on `openspec/specs/code-guardrails/spec.md` and `openspec/changes/archive/x/specs/code-guardrails/spec.md`
- **THEN** each prints auto

#### Scenario: Non-markdown and credential names
- **WHEN** `classify` runs on `openspec/specs/code-guardrails/check-guard.py` and `openspec/specs/secrets/spec.md`
- **THEN** the first prints veto and the second prints hold

### Requirement: Step-level env is auto
A change to the `env:` of one workflow or composite-action step SHALL be tier auto, not veto, when the step's `uses:` is not a gate, review, guard, merge or local action, no value mentions secrets, `github.token`, `GITHUB_TOKEN` or a github context (each of those stays hold), and no added, removed or changed env key matches `*SKIP*`, `*DISABLE*`, `*BYPASS*`, `*IGNORE*`, `CONTINUE_ON_ERROR`, `*NO_VERIFY*` or `*FORCE*`, case-insensitive. Workflow-level and job-level `env:` changes, and a step added or removed with an `env:`, SHALL stay veto. This requirement SHALL replace the clause of the pending feat-183 land-skill detector requirement that makes any `env` change veto, for one step's `env:`.

#### Scenario: Docker build summary
- **WHEN** a `docker/build-push-action` step gains `env: {DOCKER_BUILD_SUMMARY: false, DOCKER_BUILD_RECORD_UPLOAD: false}`
- **THEN** the workflow is tier auto

#### Scenario: Skip switch, gate step, secret, job env
- **WHEN** a step env gains `SKIP_TESTS: 1`, or a step that uses a review or gate action gains any env, or a job-level env changes
- **THEN** the tier is veto
- **AND** a step env value `${{ secrets.X }}` makes the tier hold
