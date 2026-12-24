## Why
fix-63. A review of the merge guards on 25 Dec 2026 found four ways a session could merge a PR that `gh pr merge` would have stopped, plus one open issue (#139) on the same path.
- `gh api graphql` with an `enqueuePullRequest` mutation passes `push-guard` (it prints `OK`; `mergePullRequest` prints `MAIN`), and `gate-self-merge` acts only on `gh pr merge`. The merge queue requires only the two test legs, gitleaks and public-safety, so a session whose merge is refused can enqueue the PR instead. A REST `PUT .../pulls/N/merge` with a query string, and a GraphQL call to `https://api.github.com/graphql`, also pass; a query read from a file (`--input`, `-F query=@file`, `$(cat file)`) is never inspected.
- `gate-self-merge` checks only that a `REVIEWED` label exists. A session applies it with the owner's own `gh` login, so the label proves nothing about who reviewed.
- `review-pass` accepts any file whose last `VERDICT` line is `VERDICT: PASS`, and the file is not tied to a head or a reviewer.
- The head-bound review applies only to `nathan-iel-tran/do-no-work` and only while `needs-human` is on the PR. Removing the label and adding `REVIEWED` skips it (#139 is the self-applied `needs-human` side of the same move).

## What Changes
- `push-guard` (reached through `autonomy-gate`): `enqueuePullRequest` joins the GraphQL merge deny list. Endpoints are normalised (scheme and host, query string, trailing slash) before the `graphql` and `pulls/N/merge` checks. A `gh api graphql` call whose query it cannot read asks.
- `gate-self-merge`, every repo: after the label and check rules, it reads who applied the newest `REVIEWED` label event. The CI bot's label (`github-actions[bot]`, type `Bot`) is trusted only when it was applied after this head's checks started and the PR has no `needs-human`; any other label is trusted only with the existing head-bound proof (literal PR number, one `--match-head-commit <head>`, no `--auto`, an owner-created `independent-review` success on the exact head). A label from any other actor, or no label event, asks. Removing `needs-human` no longer matters: the decision reads history, not the current label set.
- `review-pass <owner/repo> <pr> <sha> <verdict-file> <reviewer-agent-id>`: the verdict file must carry a `Reviewed head: <sha>` line equal to `<sha>` (the `reviewer` card emits it from its prompt), and the agent id is required. The id and the head go into the PR comment and the status description, and the gate accepts only a status whose description has that form.
- `post-pr-create` tells a session in every repo, not only do-no-work, to run `review-pass` before labelling. `claude/agents/reviewer.md` emits the `Reviewed head:` line.
- Docs, spec deltas, tests and a changelog fragment.

## Non-goals
- No change to `settings.json`, to the user's settings, or to the merge-queue ruleset. The list of checks the owner should add to the queue is in the PR, not applied here.
- No claim that `review-pass` proves a reviewer ran. The head line, the agent id and the status are strings the posting session supplies, under the same `gh` login the gate trusts.
- `claude/skills/autobuild/SKILL.md` is not touched (another change owns it); its `review-pass` call needs the new argument and is listed in the PR.
- No change to `claude-review`, to the second check, or to workflows in other repos (the-factory auto-fix gate and the like).
- A command a hook cannot see (a script file run by `bash tests/x.sh`, `curl` with a token, an editor's own network call) stays out of reach, as in `push-guard`'s documented limits.

## Impact
- Guard hooks: `gate-self-merge` and `push-guard` (through `autonomy-gate`) change, and `dnw-apply` alerts the owner. Both only get stricter. What a session could do before and cannot now: enqueue or merge through GraphQL or a query-string REST path; merge a PR whose `REVIEWED` label it added itself in any repo with no `independent-review` status on the head; merge after removing `needs-human`; post a status from a verdict file written for another head. What it can still do: everything that goes through `gh pr merge` with the review path in `post-pr-create`, with one more step (`review-pass`) in repos other than do-no-work.
- A PR the owner labels `REVIEWED` by hand (a Dependabot or fork PR, which `claude-review` skips) now makes a session's `gh pr merge` ask unless `review-pass` ran. The owner can merge it themselves or approve the prompt. The owner's login cannot be told from a session's, so it gets no shortcut.
- Installed machines need `dnw-apply` only. The wiring in `settings.json` is unchanged (`autonomy-gate` has no `if` filter). The `review-pass` call in the autobuild skill fails with a usage error until `SKILL.md` passes the agent id.
- Specs: `agent-guardrails` (new requirements), `pr-tooling` (new requirement), `session-hooks` (modified requirement).
