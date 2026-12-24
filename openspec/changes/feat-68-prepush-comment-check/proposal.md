## Why
The pipeline review of 17 to 24 Dec 2026 (round 2) found that the comment rule is only ever checked in CI: 15 failed heads on 9 of 69 PR branches in do-no-work in 7 days (4 more in the-factory), and 4 of the 7 PRs opened on 24 Dec each pushed a commit only to satisfy it. That is about 2 minutes per PR on average and 8 to 10 on the PRs it hits (0.25 extra rounds at about 8 each), all of it found after a full push.

The checker already exists and is pinned: `.github/workflows/comment-check.yml` calls the org workflow at one commit SHA, and that workflow runs `scripts/check-comments.sh <base>` from the same commit. Running that exact script before the push needs no new policy, only a way to get it onto the machine and a hook to call it, in the way `pr-size` is already called.

The same review ranked a second fix, running the touched suites on the Mini over ssh before the push (macOS-only reds, about 6 minutes per PR; #137 lost four rounds to one suite). It is not in this change; `design.md` says why.

## What Changes
- **`scripts/comment-check.sh`**: reads `.github/workflows/comment-check.yml` at the pushed commit, takes the checker repository from its `uses:` line and the checker commit from its `ref:` input (else the `uses:` SHA), fetches `scripts/check-comments.sh` and `scripts/comment-scan.awk` at that SHA from the workflow's own repository over `curl` into a per-SHA cache under `~/.cache`, and runs the checker on `origin/HEAD...<pushed sha>`, as CI does. Exit 0 when clean, exit 1 on a finding, exit 2 on an error.
- **`.pre-commit-config.yaml`**: a `comment-check` hook at the `pre-push` stage beside `pr-size`.
- A finding blocks the push unless the branch's one open PR carries the `comments-ok` label, which is what the CI workflow honours. No open PR yet means the finding blocks: the cheap place to delete a comment is before the PR exists.
- No `.github/workflows/comment-check.yml` at the pushed commit means nothing to run: exit 0 with one line saying so.
- Docs: `docs/scripts.md` card, `docs/REFERENCE.md`, `docs/config.md` (pre-push row). Tests: `tests/comment_check_test.sh`. `changelog.d/feat-68.md`.

## Non-goals
- No copy of the checker or its policy in this repo: a copy drifts from the pin CI uses, and a local pass that CI then fails is the cost this change removes.
- No change to the CI workflow, its pin or the `comments-ok` label.
- No run of the touched test suites on the Mini (see `design.md`), and no change to `bin/team-dispatch`, which carries its own fetch of the same checker.
- No installer change: `scripts/` is not installed, and the hook is repo-local config like `pr-size`.

## Impact
- No guard hook, deny rule or `dnw-apply` alert file changes; an agent can do nothing afterwards that it could not before. `.pre-commit-config.yaml` is already read by the `precommit-install` session hook, which lists `pre-push` in `default_install_hook_types`, so an installed checkout needs no step beyond pulling.
- The first push after a new checker pin makes one network fetch of two small files (20 s cap); every later push reads the cache. A push whose checker cannot be fetched fails with the cause instead of passing unchecked.
- Affected spec: `pr-tooling`.
