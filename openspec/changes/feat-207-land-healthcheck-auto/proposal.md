## Why
- On 2 Jan 2027 a runner compose PR that changed only dind healthcheck intervals (the-factory #278) was sent to the owner as hold, while the owner's rule classes a timing-only healthcheck change as auto. `land.sh` holds every `*runner*compose*` path by name.

## What changes
- `land.sh`: a runner compose path is tier auto when the base and head texts differ only in healthcheck timing lines (`interval`, `start_period`, `start_interval`, `timeout`, `retries`) in the exact form `<spaces><key>: <value>` with an unquoted ASCII duration (or one to three digits for `retries`), each under a service `healthcheck:` or an `x-*` anchor found by indentation; see design.md. The check is `claude/skills/land/compose_diff.py`, a line diff with no YAML parser.
- Everything else keeps hold: any other changed line (healthcheck `test` and `disable` included), a quoted, commented, zero-led or non-ASCII value, CRLF, tabs, a BOM, the file added, removed, renamed or not a regular file, missing python3, no merge base, a fetch failure.
- The narrowing removes only the two compose patterns. A path that matches any other hold or veto pattern, the policy's `owner_only` or `human_floor` keeps its tier.
- `land.sh classify` has no network and still prints hold for these paths.
- Owner-approved scope addition (2 Jan 2027, same PR): markdown under `openspec/specs/` and `openspec/changes/` (archives included) is no longer veto for a guard, gate, review or policy word in its name; job-autopilot #151 went veto only for `openspec/specs/code-guardrails/spec.md` and its archived copies. Hold patterns (credentials, secrets, tokens, keys), the policy's `owner_only` and `human_floor`, and every non-markdown file under `openspec/` keep their tier.
- Owner-approved scope addition (same PR): in `workflow_diff.py` a change to a step-level `env:` is auto (it was veto) when the step's `uses:` is not a gate, review, guard, merge or local action, no value mentions secrets, `github.token`, `GITHUB_TOKEN` or a github context (those stay hold), and no added, removed or changed key matches `*SKIP*`, `*DISABLE*`, `*BYPASS*`, `*IGNORE*`, `CONTINUE_ON_ERROR`, `*NO_VERIFY*` or `*FORCE*`, case-insensitive. Workflow-level and job-level `env:` stay veto, and so does a step added or removed with an `env:`.
- `SKILL.md`, `docs/skills.md` and the `land-skill` spec delta describe all three.

## Stricter readings chosen
- Text, not parsed YAML: an earlier design compared parsed trees, and three review rounds kept finding spellings that Docker Compose (Go yaml.v3) reads differently from the Python parser (`0443`, `0x10`, `.inf`, timestamps). A changed line that is not a plain timing line is hold, so no parser agreement is needed.
- A comment-only change or a reorder is hold (a text change), the price of having no parser.
- An anchor on the changed mapping may be used only as `healthcheck: *name`; any other use of it (`<<: *name`, `labels: *name`) is hold.

## Non-goals
- No change to the review chain or the reviewer rules. `cmd_chain` uses `tier_of`, so a delta link that touches openspec markdown with a guard or gate name no longer forces a fresh full review.

## Impact
- Merge-gate code (`land.sh`, veto tier): the owner merges this PR.
