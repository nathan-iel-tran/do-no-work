## Decisions

**A separate workflow, not a job in `ci.yml`.** The override is a label, so the check has to run on `labeled` and `unlabeled`. Adding those types to `ci.yml` would re-run the macOS test job on every label change (the CI review applies `REVIEWED`, so on every PR) and the `ci-${{ github.ref }}` concurrency group would cancel a run in flight. `comment-check.yml` already solves the same problem the same way. The check name is still `pr-size`.

**Numbers from the API.** The event payload's `additions`/`deletions` include the excluded files and go stale on a re-run, so `pr-size event` reads only the PR number and repo from the payload, then `gh api repos/<repo>/pulls/<n>` (labels, `changed_files`) and `.../pulls/<n>/files` (per-file additions and deletions, paginated). Labels are read live, so re-running a failed job after adding `large-pr` passes. The files endpoint stops at 3000 files; when it lists fewer files than `changed_files` the check exits 2 rather than undercount.

**Config from the base commit, script from the PR checkout.** A PR that edits `.github/pr-size.conf` (`exclude *`, `limit 99999`, or `label REVIEWED`, which `claude-review` then applies) must not change its own check, so `event` reads the config with the contents API at `base.sha`, and `local` with `git show BASE:`; absent means the defaults, any other read error exits 2. `label` values automation sets (REVIEWED, needs-human, ready, claimed:eng, question, epic, role:*) are refused at parse time. The script itself cannot come from the base: that fails for the PR that adds it, as `public-safety` would. Instead `bin/pr-size`, `.github/pr-size.conf` and `.github/workflows/pr-size.yml` are on `human_floor` in `.github/review-policy.json`, so an edit to any of them is `needs-human` and no AI review can approve it.

**Exit codes.** 0 within the limit or overridden, 1 over the limit, 2 when the numbers cannot be read (bad payload, API failure, short file list). A failure to read is never a pass.

**Glob rules.** Patterns are shell `case` globs against the whole path: `*` also matches `/`, so `tests/fixtures/*` covers everything below it. No regex, nothing that needs bash 4.

**Engineer side: prompt and question, not eng.md and a partial PR.** The checks section of the run prompt is the one place both `eng` and `designer` read, so the instruction lives there with one test, not in each agent file. Over the limit the engineer asks instead of opening a part-PR: a PR that says `Part of #n` would leave the issue claimed with no run to finish it, and a `question` already has the answer-and-resume path.

**Local mode.** `local` mode uses `git diff --numstat -z BASE...HEAD` (NUL-separated, so a non-ASCII path is never quoted and matches the API's name) with rename detection, the same exclusions and the same limit, so the engineer sees the number CI will see. `BASE` defaults to the `origin/HEAD` symbolic ref and the command fails when neither exists.
