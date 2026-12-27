## Why
On 25 Dec 2026 an engineer run on a fleet repo finished its work, then `git commit` failed with exit 128 "Author identity unknown", three runs in a row. The issue ended `blocked` with the work staged and a person committed, pushed and opened the PR by hand. The engineer's `HOME` is a sandbox home and the worktree carries no identity, so the environment `team-dispatch` builds has no commit identity at all (issues #178, #171).

## What Changes
- The engineer environment carries `GIT_AUTHOR_*` and `GIT_COMMITTER_*` name and email, set beside the credential helper, and any such variable inherited through `eng_env` is dropped.
- Default identity is the engineer GitHub App's bot: `<app-slug>[bot]` and `<bot-user-id>+<app-slug>[bot]@users.noreply.github.com`, resolved from GitHub in the same call sequence that mints the run's token: the slug with the App JWT, the bot user's id with the minted installation token.
- Config key `eng_git_identity` (`name`, `email`) overrides the bot default; it is validated like `team_identity`.
- A run whose identity cannot be resolved or fails validation is refused before a worktree is made, with the reason logged and recorded. No host, `git log` or invented fallback.
- The `eng` and `designer` cards say the identity is provided and must not be set or copied.

## Impact
- Affected spec: `software-team`.
- Affected code: `bin/team-dispatch`, `bin/team-lib.sh`, `claude/agents/eng.md`, `claude/agents/designer.md`, `docs/team.md`, tests.
- No new installed file, so no installer change. Out of scope: resuming a run that left commits in its worktree (#175), the stale-engine check (#170).
