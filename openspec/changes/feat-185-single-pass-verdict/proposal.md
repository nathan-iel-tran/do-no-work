## Why
- Measured 26-28 Dec over 503 verdicts: on a head that already held a full-scope Opus PASS, 9 of 27 repeat reviews flipped to BLOCK with no code change. The second fresh draw is noise and costs an Opus round per PR.
- A `claude-review / review` check that only routed a PR to needs-human is red although nothing is wrong; with a full PASS on the same head it should not block the merge (supersedes the routing part of #233).

## What Changes
- `land` and `autobuild` take the builder's own final full-scope Opus PASS on the exact head, with its reviewer agent ID, as the merge verdict. A second fresh reviewer is spawned only when there is no such PASS, or it is for another head or scope.
- `land.sh check --verdict <file>` now also needs `--reviewer <agent-id>`. It finds `agent-<id>.meta.json` under `$DNW_TRANSCRIPT_ROOT` (default `~/.claude/projects`), requires `agentType` `reviewer` and requires the verdict file's last `Review scope`, `Reviewed head` and `VERDICT` lines to equal those in the reviewer transcript's final report. It keeps refusing a short or other head, a delta scope and a BLOCK. The printed `review-pass` line carries the reviewer id.
- `land.sh report <agent-id>` prints that reviewer's final report from its transcript, so the main session can save the implementer's reviewer report verbatim as the verdict file.
- `bin/review-pass` applies the same reviewer check before posting.
- `land.sh` does not count a red `claude-review / review` as red when every failure annotation of that job is `not auto-approved, labelled needs-human: <t2|review_config|human_floor|unseen|size>[, ...]` and a full PASS verdict on the same head is given. A real finding (`t2, important`) stays red.

## Non-goals
- No default-allow or allowlist widening (#233's other part).
- No change to the reviewer card, hooks or workflows.

## Threat
- **Threat:** the builder chooses its reviewer's prompt and could hand `land` a verdict it wrote, or one from a reviewer of another head or a delta. The verdict binds to the full 40-character head, read the same way by `land.sh` and `review-pass` (the last `Reviewed head` line, in the file and in the report, must be exactly `Reviewed head: <sha>`, so an appended no-space or later head line is refused), to `Review scope: full` and to a transcript of a `reviewer`-card agent (read-only: Read, Grep, Glob) whose final report carries the same three lines. The report is the reviewer's `SubagentHandback` message (else its last text) and the reviewer must be `finished`. This does not stop a builder with Write access forging a transcript and meta file under `~/.claude/projects`, or pointing `DNW_TRANSCRIPT_ROOT` at a directory of its own (the variable exists for tests), nor a reviewer given a prompt that steers it to PASS.

## Impact
- `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `claude/skills/autobuild/SKILL.md`, `bin/review-pass` (veto tier: changes what decides REVIEWED), `tests/land_test.sh`, `tests/review_pass_test.sh`, changelog fragment.
- Docs for the verdict flow (`docs/skills.md`, `docs/scripts.md`, `docs/operations.md`, `docs/hooks.md`) and the `post-pr-create.sh` reviewer text (a hook change, veto tier) are updated to name the `reviewer` card and the agent id.
