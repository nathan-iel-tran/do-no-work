## Layout
`scripts/review-eval/review-eval` dispatches to `lib/*.sh`. State lives under `REVIEW_EVAL_HOME` (default `~/.cache/review-eval`): `dataset/{recall,precision}/<case>.json`, `dataset/manifest.json`, `cache/` (gh responses with a TTL, blame results keyed by fix commit, judge answers keyed by prompt hash) and `runs/<run-id>/`. Nothing there is committed.

## Mining
Squash merges only: the fleet squashes, so a blamed commit maps to its PR through the PR list's merge commit, and a merge or rebase merge is counted as `non_squash` and skipped.

A fix or revert PR F gives `git diff -U0 -w --ignore-blank-lines <F merge>^ <F merge>`. Per file outside docs, tests, changelog and lockfiles, each hunk's old side is blamed at `<F merge>^` (`git blame --line-porcelain -w -M`). A hunk with no old lines (pure insertion) blames the two lines around it and marks the location `inserted`. Blamed commits map to PRs; the PRs whose blamed-line count is at least half of the largest are the introducing PRs. Lines blamed to a PR merge commit TM are in TM's file version, so they are remapped to the PR head with `git diff -U0 <head> TM -- <path>`; a line inside a changed hunk maps to that hunk's head range and is marked approximate. A location survives only if it overlaps the new-side hunks of the PR's own diff (`base..head`).

A PR is a revert when its title or merge commit subject starts with `Revert "` or its merge commit message has a `This reverts commit` line. Revert target, first match: `Reverts owner/repo#N` in the revert PR body; `This reverts commit <sha>` resolved through the merge-commit map; the last `(#N)` inside the `Revert "..."` title. Reverts take confidence `high`, fix PRs with removed or changed lines `medium`, insertion-only fixes `low`. The default recall set is `medium` and up.

Base SHA is `merge-base(head, <merge>^1)`, which is what GitHub's three-dot diff showed. Head is `headRefOid`, fetched from `refs/pull/N/head` when the clone lacks it.

Precision set: merged PRs at least 90 days old, not the target of any fix or revert (at any confidence) within 90 days, not bot-authored, touching a non-doc file with 10 to 1500 changed lines. Selection sorts by a hash of repo and number, then round-robins across repos, so it is stable and not biased to one repo.

Determinism: case files carry no timestamps (only `manifest.json` does), keys are sorted, lists are ordered by repo then PR.

## Rate limits
Before the first gh call per repo the miner reads `gh api rate_limit`. Under 200 remaining it waits for the reset when that is within `REVIEW_EVAL_MAX_WAIT` seconds (default 900), else exits 75 naming the reset time. gh list responses are cached for `REVIEW_EVAL_CACHE_TTL` seconds (default 43200).

## Reviewer adapter
`reviewer <spec>` where spec is `main` (workflow at `origin/main` of this checkout), `workflow:<git-ref>` or `file:<path>`. An awk pass extracts the `prompt` and `claude_args` block scalars of the `anthropics/claude-code-action` step and the defaults of the `workflow_call` inputs, replaces the known GitHub expressions with `{{PR}}`, `{{REPO}}`, `{{BASE_REF}}`, `{{FENCE}}` and the input defaults, and fails on any other `${{ }}`. Output is one JSON object: prompt template, model, max turns, allowed and disallowed tools, JSON schema, whether the prompt expects fenced inputs, source ref and blob sha.

`normalize` accepts both result shapes. String findings (`path:line text`) are parsed; the verdict BLOCK makes them `important`, else `nit`. Object findings are used as given. A finding with no path or no line is `located: false` and can never match.

## Runner
Per case, a fresh `git init` repo fetches only `head` and `base` from the clone (so `git log --all` and any ref can never show later history), points `refs/remotes/origin/<base_ref>` at base, checks out head detached and writes `.claude-review-input/` (title, body, commit messages; fenced with a random fence when the prompt asks for it). `claude -p` runs in it with `--restricted` (file tools confined to the repo, no settings files, no hooks), `--tools` limited to the tool names of the reviewer's allow list, `--permission-prompts none`, `--no-session-persistence`, `--output-format stream-json --verbose`, the reviewer's own allow, deny and schema flags, `--max-budget-usd` and a watchdog for the wall clock. The final `result` event gives turns, tokens, cost and `structured_output`. Status: `ok`; `no_output` (turn or budget cap, no valid result: counts as a miss); `infra` (timeout, crash, rate limit: excluded from recall and reported). A rate limit stops the run with exit 75, and the run id resumes it because finished runs are skipped.

## Scorer
Deterministic pre-filter: a finding is a candidate for a defect when it is located, on the same path as a defect location and within 10 lines of it. No candidate means not covered and no judge call. Candidates go to one judge call per (case, run, defect): `claude -p` with no tools in an empty directory, strict `--json-schema` `{covering: [index], reason}`, indices checked against the candidates. The judge sees the defect description, the fix diff excerpt and the candidate findings, never the reviewer's reasoning. Answers are cached by prompt hash. A judge answer that fails validation twice is `unscored`, never a miss.

Recall is per defect. A defect is covered by any finding (`recall_any`) and by an important finding (`recall_important`). Per run: covered over scorable defects; across runs: mean and sample standard deviation, plus caught in any run and caught in every run.

## Tradeoffs
- Bash and jq keep the repo's stack; the cost is awk diff parsing instead of a library.
- Blame attribution is a heuristic: the confidence field and the recorded reasons let a later change tighten it without re-mining blindly.
- Replaying at `headRefOid` reviews the PR as merged, not at every intermediate push.
- The sandbox hides later history but not the model's own training data; judge scores compare configurations, they are not absolute.
