## Why
`eng` and `designer` run `dnw-verify` after their last commit; the `implementer` card never mentions it, so most interactive PRs ship without anyone driving the app. The owner approved closing the gap on 2 Jan.

## What Changes
- `claude/agents/implementer.md` gains a Work step: after the last commit and before the review, `dnw-verify --check`; with a verify skill and a diff that changes what the running app does, `dnw-verify --feature` and its receipt summary under Proof. A failure is fixed at its cause; one it cannot fix, or that also happens on the base, is reported under Proof and Open, never looped. The receipt goes after the `pr-proof` block's closing `</details>` so `pr-push` keeps it. No skill, or a diff that cannot change the app, is one line under Proof and does not block.
- `dnw-verify` already writes the HEAD commit and a dirty flag into the receipt, so a receipt belongs to one commit. The card says a later fix that changes what the app does is verified again; any other keeps the receipt and Proof shows its commit; an uncommitted receipt does not count.
- `tests/implementer_agent_test.sh` fails when the step is removed.

## Impact
- Specs: `implementer-agent` (requirement added).
- Code: `claude/agents/implementer.md`, `tests/implementer_agent_test.sh`, `docs/skills.md`, `docs/scripts.md`, `docs/operations.md`, `docs/team.md`, `changelog.d/feat-205.md`.
