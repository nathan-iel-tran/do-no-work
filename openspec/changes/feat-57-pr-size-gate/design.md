## Decisions

**A separate workflow, not a job in `ci.yml`.** The override is a label, so the check has to run on `labeled` and `unlabeled`. Adding those types to `ci.yml` would re-run the macOS test job on every label change (the CI review applies `REVIEWED`, so on every PR) and the `ci-${{ github.ref }}` concurrency group would cancel a run in flight. `comment-check.yml` already solves the same problem the same way. The check name is still `pr-size`.

**Numbers from the API.** The event payload's `additions`/`deletions` include the excluded files and go stale on a re-run, so `pr-size event` reads only the PR number and repo from the payload, then `gh api repos/<repo>/pulls/<n>` (labels, `changed_files`) and `.../pulls/<n>/files` (per-file additions and deletions, paginated). Labels are read live, so re-running a failed job after adding `large-pr` passes. The files endpoint stops at 3000 files; when it lists fewer files than `changed_files` the check exits 2 rather than undercount.

**Script and config come from the PR's own checkout.** `public-safety` reads its script from the base commit, but that cannot work for the PR that adds the script, and the config would be unreadable the same way. A PR that edits `bin/pr-size` or `.github/pr-size.conf` shows that in its diff; the reviewer owns it.

**Exit codes.** 0 within the limit or overridden, 1 over the limit, 2 when the numbers cannot be read (bad payload, API failure, short file list). A failure to read is never a pass.

**Glob rules.** Patterns are shell `case` globs against the whole path: `*` also matches `/`, so `tests/fixtures/*` covers everything below it. No regex, nothing that needs bash 4.

**Engineer side: prompt and question, not eng.md and a partial PR.** The checks section of the run prompt is the one place both `eng` and `designer` read, so the instruction lives there with one test, not in each agent file. Over the limit the engineer asks instead of opening a part-PR: a PR that says `Part of #n` would leave the issue claimed with no run to finish it, and a `question` already has the answer-and-resume path.

**Local mode.** `local` mode uses `git diff --numstat BASE...HEAD` with rename detection, the same exclusions and the same limit, so the engineer sees the number CI will see. `BASE` defaults to the `origin/HEAD` symbolic ref and the command fails when neither exists.
