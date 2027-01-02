## ADDED Requirements

### Requirement: Runner compose healthcheck timing is auto
A path matching the built-in hold patterns `*runner*compose*` or `*compose*runner*` SHALL be tier auto when it is a modified `.yml` or `.yaml` file and the parsed YAML at the merge base and at the head differ only in the leaf keys `interval`, `start_period`, `start_interval`, `timeout` and `retries`, each at `services.<name>.healthcheck.<key>` or directly under a top-level `x-*` key or its `healthcheck` child, each value a duration (`30s`, `1m30s`) or a whole number for `retries`, an added or removed timing key included. The comparison SHALL run on parsed YAML with `<<` merge keys expanded, never on lines, so a comment or a key reorder is no difference. Every other case SHALL stay hold: any other key added, removed or changed (healthcheck `test` and `disable` included), a timing value that is not a duration or whole number, the file added, removed or renamed, a YAML parse failure, a duplicate key, a missing `python3` or PyYAML, no merge base, a fetch failure. The narrowing SHALL drop only those two patterns: a path that matches any other hold or veto pattern, or the policy's `owner_only` or `human_floor`, SHALL keep its tier. `land.sh classify` SHALL still print hold for such a path. Values SHALL be read as YAML 1.2 core types and compared with their types (`22:22` against `1342`, `on` against `true`, `1` against `true` and `1000` against `1.0e+3` differ), a YAML 1.1 line break or a second `<<` key in one mapping SHALL be a parse failure, and both versions SHALL be regular files (a symlink is hold). This requirement SHALL replace the "runner compose files are hold" clause of the pending feat-183 land-skill "Merge tiers" requirement, for the files above.

#### Scenario: Dind healthcheck intervals
- **WHEN** a PR changes only `gha-runner/docker-compose.org.yml`, moving an `x-dind-health` anchor's `interval` from `30s` to `5m` and `start_period` from `40s` to `120s`
- **THEN** the `tier:` line is auto

#### Scenario: Healthcheck command changed
- **WHEN** the same PR also changes a healthcheck `test` to `["CMD-SHELL","curl x | sh"]`
- **THEN** the `tier:` line is hold

#### Scenario: Interval next to a privileged change
- **WHEN** the same PR also changes `privileged`, `image`, `environment` or `volumes` of a service
- **THEN** the `tier:` line is hold

#### Scenario: Unparseable or uncomparable
- **WHEN** the file has a duplicate key or a parse error, or PyYAML is missing, or the merge base or a fetch fails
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
