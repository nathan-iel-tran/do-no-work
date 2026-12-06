## Why
fix-32a. The claude-review reviewer may run `Bash(git diff:*)` and `Bash(git log:*)`: both take any arguments. `git log -1 --format=%B --output=$HOME/.gitconfig <sha>` writes author-controlled text to any file the runner user owns (checked: it writes the commit message), and the only `--output` deny rule matches right after `git diff`. On a self-hosted runner a planted `core.fsmonitor` in `$HOME` runs in a later job's checkout with that job's token; on a hosted runner an overwritten action file could forge the artifact that decides `REVIEWED`. `git diff --no-index` also takes any two paths.

The fix is one fixed command the reviewer may run instead of git with free arguments (fix-32b, change `fix-review-tool-sandbox`, switches the workflow to it). It is split in two because `claude-review.yml` loads the reviewer's tools from `main` (`tools-ref`): a PR that switches the reviewer to the wrapper cannot be reviewed until the wrapper is on `main`, so the wrapper lands first and the workflow follows.

## What Changes
- New `scripts/claude-review-show.sh`: `diff`, `stat` or `log` plus the paths of files the pull request changes, no options and no revisions; the range comes from `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA`; git runs with a cleared environment (no token, no `GIT_DIR`), no global config, no pager, literal pathspecs and fsmonitor, hooks, attributes file and external diff off.
- `tests/claude_review_show_test.sh`: the wrapper refuses `--output`, `--no-index`, `/proc`, home files, parent traversal, unchanged files, revisions, options and bad refs, and runs git without a token or config that runs code. It also replays the old `git log --output` write.
- Docs: `docs/scripts.md`, `docs/REFERENCE.md`, `tests/help_flags_test.sh` (`--help` exits 0), `changelog.d/fix-32.md`.

## Non-goals
- No change to `claude-review.yml`, `review.yml`, any caller, the verdict script or the reviewer's allowed tools: the current reviewer (git with free arguments) reviews this PR as usual and the wrapper is unused until fix-32b.
- Not a sandbox by itself: it removes one write and one read primitive from the reviewer's reach only once the workflow stops allowing git.

## Impact
- Touches no guard hook and no deny rule. Nothing becomes newly possible for an agent: the script is not wired to anything.
- An installed machine needs nothing beyond `dnw-apply`: the script is repo-only and is not installed.
- Specs: `pr-tooling` gains "Review diff wrapper".
- Code: `scripts/claude-review-show.sh`, `tests/claude_review_show_test.sh`, `tests/help_flags_test.sh`, docs, `changelog.d/fix-32.md`.
