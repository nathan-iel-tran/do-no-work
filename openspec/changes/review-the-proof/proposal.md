## Why
The fleet `pr-template` check only proves that a `## Proof` section exists, so "tested locally" passes. The `claude-review` reviewer never reads the proof, and it lets newly added comments that excuse questionable code through. A clean review applies `REVIEWED` without anyone checking that the proof matches the change.

## What Changes
- The `claude-review` reviewer prompt reads the PR body from a runner temp file (saved via an env var, never interpolated into the prompt) as untrusted data and must verify the `## Proof` section: it has to be real output (test run, command output, screenshot), not a claim; it has to cover the files and behaviour the diff touches; a mismatched test count, output from unrelated tests, or a behaviour change with no proof is a blocking finding.
- Where cheap, the reviewer cross-checks the proof with its read-only tools: the named test file exists in the diff or repo, and the test names in the output exist.
- The reviewer treats newly added comments that justify or explain away questionable code as a finding; the fix is to change the code. Allowed comments: license headers, public API doc comments, vendor/platform/protocol constraints with a link, lint suppressions with a reason.
- A failed proof check is a `BLOCK` verdict, so the existing verdict script keeps `REVIEWED` off. No change to the verdict script.

## Impact
- Specs: `pr-tooling` (reusable review workflow modified).
- Code: `.github/workflows/claude-review.yml`, new `tests/claude_review_prompt_test.sh`, `tests/claude_review_verdict_test.sh`, `docs/config.md`.
- The PR body is read at the time the review runs; editing the body afterwards does not re-run the review.
