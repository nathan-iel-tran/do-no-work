## Why
Bumping the `claude-review` pin in every fleet caller was done by hand-scripting the GitHub contents API. For files over 1 MB that endpoint returns `content: ""` (encoding `none`), so the script wrote an empty CHANGELOG.md. `repo-bootstrap --review` cannot do the job: it re-renders the whole caller from the template, but real callers diverge (custom `runs-on`, no `# do-no-work <short>` comment, a pre-rename owner).

## What Changes
- New `bin/review-pin-bump`: for each fleet repo, rewrites only the pin SHA, its trailing comment, `tools-ref` and (for a renamed repo) the owner on the `uses:` line of `.github/workflows/review.yml`, and opens a PR.
- Reads file contents only with the raw media type, and refuses to write on an empty body, a changed line count or any diff outside the four fields.
- New static test: no `bin/*` script reads contents-API file bodies without the raw media type.

## Non-goals
- No new dependency (Dependabot ignores `tools-ref` and needs tags; Renovate needs an app or self-hosting).
- Never closes stale pin PRs, never touches CHANGELOG or any other file.

## Impact
- Touches no guard hook and no deny rule.
- Specs: `pr-tooling` gains "Review pin bump".
- Code: `bin/review-pin-bump`, `tests/review_pin_bump_test.sh`, docs, `changelog.d/feat-27.md`.
