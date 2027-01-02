## Why
- job-autopilot #151 went veto only because `openspec/specs/code-guardrails/spec.md` and its archived copies have `guardrail` in the name, and because a step-level `DOCKER_BUILD_SUMMARY: false` env counted as a workflow veto key. Both cost an owner yes on a change with no guard content.
- A runner compose healthcheck-only change (the-factory #278) was also in scope at first; the owner dropped it (2 Jan 2027) after a parsed and a text design each kept finding bypasses, so runner compose paths keep their tier on main.

## What changes
- `land.sh`: markdown under `openspec/specs/` and `openspec/changes/` (archives included) is no longer veto for a guard, gate, review or policy word in its name. Hold names (credentials, secrets, tokens, keys), the policy's `owner_only` and `human_floor`, and every non-markdown file under `openspec/` keep their tier. The review chain applies the same tier function to a delta link.
- `workflow_diff.py`: a change to one step's `env:` is auto (it was veto) when the step's `uses:` is not a gate, review, guard, merge, Claude, Anthropic, gitleaks, sandbox, egress, firewall, allowlist or local action, the env is a mapping, no value mentions the hold strings (secrets, `github.token`, `GITHUB_TOKEN`, `GH_TOKEN`, a github context), and no changed key matches `*SKIP*`, `*DISABLE*`, `*BYPASS*`, `*IGNORE*`, `CONTINUE_ON_ERROR`, `*NO_VERIFY*`, `*FORCE*` or `ACTIONS_ALLOW_UNSECURE_COMMANDS`. Workflow-level and job-level `env:` stay veto, and so does a step added or removed with an `env:`.
- `SKILL.md`, `docs/skills.md` and the `land-skill` spec delta describe both.

## Stricter readings chosen
- A step env on a gated, review, Claude, gitleaks or sandbox style action stays veto, because the env can steer what that action does.
- A step added or removed with an `env:` stays veto.

## Non-goals
- No change to runner compose paths (they stay hold), the review chain rules or the reviewer rules.

## Impact
- Merge-gate code (`land.sh`, `workflow_diff.py`, veto tier): the owner merges this PR.
- The feat-206 carry (a review PASS carried over a clean merge of main for tier-auto PRs that change no workflow or local action) makes openspec markdown PRs eligible for the carry; a step-env workflow PR is a workflow change and gets no carry.
