## ADDED Requirements

### Requirement: OpenSpec markdown is not veto by name
A `.md` path under `openspec/specs/` or `openspec/changes/` (archives included) SHALL NOT be tier veto because its name matches a veto name pattern (`*guard*`, `*-gate*`, `*review-policy*` and the like). The built-in hold names (credentials, secrets, tokens, keys and the rest), the policy's `owner_only` and `human_floor`, and the rules for every other file under `openspec/` SHALL still apply. The review chain SHALL judge a delta link that touches such a file the same way (it does not force a fresh full review). This requirement SHALL replace the veto-name clause of the pending feat-183 land-skill "Merge tiers" requirement, for the files above.

#### Scenario: Guardrails spec
- **WHEN** `classify` runs on `openspec/specs/code-guardrails/spec.md` and `openspec/changes/archive/x/specs/code-guardrails/spec.md`
- **THEN** each prints auto

#### Scenario: Non-markdown and credential names
- **WHEN** `classify` runs on `openspec/specs/code-guardrails/check-guard.py` and `openspec/specs/secrets/spec.md`
- **THEN** the first prints veto and the second prints hold

#### Scenario: Chain delta
- **WHEN** a review chain delta link changes `openspec/specs/pr-checks-gate/spec.md` and `src/ok.sh`
- **THEN** the chain is accepted
- **AND** a delta link that changes `openspec/specs/x/check-guard.py` is refused

### Requirement: Step-level env is auto
A change to the `env:` of one workflow or composite-action step SHALL be tier auto, not veto, when the step's `uses:` is not a gate, review, guard, merge, Claude, Anthropic, gitleaks, sandbox, egress, firewall, allowlist or local action, the env is a mapping, no value mentions secrets, `github.token`, `GITHUB_TOKEN`, `GH_TOKEN` or a github context (each of those stays hold), and no added, removed or changed env key matches `*SKIP*`, `*DISABLE*`, `*BYPASS*`, `*IGNORE*`, `CONTINUE_ON_ERROR`, `*NO_VERIFY*`, `*FORCE*` or `ACTIONS_ALLOW_UNSECURE_COMMANDS`, case-insensitive. Workflow-level and job-level `env:` changes, and a step added or removed with an `env:`, SHALL stay veto. This requirement SHALL replace the clause of the pending feat-183 land-skill detector requirement that makes any `env` change veto, for one step's `env:`.

#### Scenario: Docker build summary
- **WHEN** a `docker/build-push-action` step gains `env: {DOCKER_BUILD_SUMMARY: false, DOCKER_BUILD_RECORD_UPLOAD: false}`
- **THEN** the workflow is tier auto

#### Scenario: Skip switch, gated step, job env, removed step
- **WHEN** a step env gains `SKIP_TESTS: 1`, or a step that uses a review, gate or `anthropics/claude-code-action` action gains any env, or a job-level env changes, or a step that has an env is removed
- **THEN** the tier is veto

#### Scenario: Secret in a step env
- **WHEN** a step env value is `${{ secrets.X }}` or the key is `GH_TOKEN`
- **THEN** the tier is hold
