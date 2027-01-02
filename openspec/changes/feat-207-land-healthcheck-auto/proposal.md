## Why
- On 2 Jan 2027 a runner compose PR that changed only dind healthcheck intervals (the-factory #278) was sent to the owner as hold, while the owner's rule classes a timing-only healthcheck change as auto. `land.sh` holds every `*runner*compose*` path by name.

## What changes
- `land.sh`: a runner compose path is tier auto when the parsed YAML at the merge base and at the head differ only in the leaf keys `interval`, `start_period`, `start_interval`, `timeout` and `retries`, at `services.<name>.healthcheck.<key>` or directly under a top-level `x-*` key (or its `healthcheck` child), with a duration or whole-number value. The comparison is `claude/skills/land/compose_diff.py`, on parsed YAML with `<<` merge keys expanded, never on lines.
- Everything else keeps hold: any other key added, removed or changed (healthcheck `test` and `disable` included), a non-scalar or malformed timing value, the file added, removed or renamed, a parse failure, a duplicate key, missing python3 or PyYAML, no merge base, a fetch failure.
- The narrowing removes only the two compose patterns. A path that matches any other hold or veto pattern, the policy's `owner_only` or `human_floor` keeps its tier.
- `land.sh classify` has no network and still prints hold for these paths.
- Owner-approved scope addition (2 Jan 2027, same PR): markdown under `openspec/specs/` and `openspec/changes/` (archives included) is no longer veto for a guard, gate, review or policy word in its name; job-autopilot #151 went veto only for `openspec/specs/code-guardrails/spec.md` and its archived copies. Hold patterns (credentials, secrets, tokens, keys), the policy's `owner_only` and `human_floor`, and every non-markdown file under `openspec/` keep their tier.
- Owner-approved scope addition (same PR): in `workflow_diff.py` a change to a step-level `env:` is auto (it was veto) when the step's `uses:` is not a gate, review, guard, merge or local action, no value mentions secrets, `github.token`, `GITHUB_TOKEN` or a github context (those stay hold), and no added, removed or changed key matches `*SKIP*`, `*DISABLE*`, `*BYPASS*`, `*IGNORE*`, `CONTINUE_ON_ERROR`, `*NO_VERIFY*` or `*FORCE*`, case-insensitive. Workflow-level and job-level `env:` stay veto, and so does a step added or removed with an `env:`.
- `SKILL.md`, `docs/skills.md` and the `land-skill` spec delta describe all three.

## Stricter readings chosen
- A timing key under an `x-*` key counts only one or two levels down (`x-a.interval`, `x-a.healthcheck.interval`), so an `x-*` block cannot carry a timing-named key anywhere deeper.
- A timing key added or removed counts as a timing change; a `healthcheck` block added or removed does not.

## Non-goals
- No change to the review chain or the reviewer rules. `cmd_chain` uses `tier_of`, so a delta link that touches openspec markdown with a guard or gate name no longer forces a fresh full review.

## Impact
- Merge-gate code (`land.sh`, veto tier): the owner merges this PR.
