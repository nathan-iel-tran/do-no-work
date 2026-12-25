## 1. Tests first
- [x] 1.1 `tests/merge_routes_test.sh`: the GraphQL `enqueuePullRequest` payload, the other merge mutations, URL and query-string spellings, and the REST `pulls/<n>/merge` forms deny through `push-guard.py` and `autonomy-gate.sh`; an unreadable query asks; reads and ordinary mutations are left alone
- [x] 1.2 `tests/hooks_test.sh`: provenance rows (CI bot, owner login, other actor, no event, newest event unlabeled), stale CI label on an old head, owner label on a new head with a status only on the old head, `needs-human` removed then `REVIEWED` self-applied in do-no-work and in another repo, status description form
- [x] 1.3 `tests/review_pass_test.sh`: head line required and equal to `<sha>`, replayed verdict from another head refused, agent id required, id in the comment and status description, the reviewer card asks for the head line
- [x] 1.4 `tests/hooks_test.sh` post-pr-create: every repo runs `review-pass` with the agent id

## 2. Code
- [x] 2.1 `claude/hooks/push-guard.py`: `enqueuePullRequest`, endpoint normalisation, unreadable-query ask
- [x] 2.2 `claude/hooks/gate-self-merge.sh`: provenance and the head-bound rules for every repo
- [x] 2.3 `bin/review-pass`: head line, agent id, status description
- [x] 2.4 `claude/hooks/post-pr-create.sh` and `claude/agents/reviewer.md`

## 2b. Review round 1 findings
- [x] 2b.1 Endpoint normalisation: `#fragment`, scheme case, percent-encoding, dot segments, repeated slashes (tests first in `tests/merge_routes_test.sh`)
- [x] 2b.2 Unreadable query: quote-aware shell-expansion test over the whole segment, no `query` field asks
- [x] 2b.3 CI-bot allow needs the head pin too; `post-pr-create` CI hint carries `--match-head-commit <head>`
- [x] 2b.4 `Merge gate` MODIFIED; supersession of `feat-59-sha-bound-review` and archive order in design.md
- [x] 2b.5 Claims about `review-pass` reworded (unedited file, unverified id); the workflow-rewrite trust is stated, not claimed closed
- [x] 2b.6 `docs/diagrams/guardrails*` gate wording

## 2c. Review round 2 findings
- [x] 2c.1 Brace expansion and unquoted globs hide a mutation name: ask (tests first)
- [x] 2c.2 Leading `..` in the endpoint: deny (tests first)
- [x] 2c.3 `docs/hooks.md` post-pr-create card carries the pin

## 2d. Review round 3 findings
- [x] 2d.1 `gh api` endpoint hidden behind an unquoted command substitution, a backtick, a glob, or missing: ask (tests first)

## 2e. Review round 4 findings
- [x] 2e.1 The unreadable-`gh api` ask must not replace a merge deny (substitution after a merge endpoint or query): tests first
- [x] 2e.2 A REST merge method hidden in a short-flag cluster, backtick, `$VAR` or brace expansion: cluster parsed, extra words ask (tests first)

## 2f. Review round 5 findings
- [x] 2f.1 Redirections are not extra `gh api` words: `2>/dev/null`, `> file`, `--input - <<EOF` make no decision, a redirection before the endpoint does not hide it (tests first)

## 2g. Review round 6 findings
- [x] 2g.1 Redirections and comments are removed from the segment in `scan` (quote-aware), not counted: a spaced redirection before the endpoint no longer hides it, a `>` in a flag value no longer offsets an extra word (tests first)

## 2h. Review round 7 findings
- [x] 2h.1 `2>&1`, `&>file`, `>&file` no longer cut the segment, so flags after them are still read as the `gh` call (tests first)

## 2i. Review round 8 findings
- [x] 2i.1 `>& file`, `<& 3`, `2>& 1` with a space: the `&` belongs to the operator; an escaped `\>` before a `&` still cuts (tests first)
- [x] 2i.2 A mutating call whose endpoint holds `$VAR` denies when the endpoint is a merge or protection route with the variables read as placeholders, and still asks otherwise (tests first)

## 3. Docs
- [x] 3.1 `docs/hooks.md` (autonomy-gate, gate-self-merge, post-pr-create), `docs/scripts.md` (`review-pass`), `docs/operations.md` (merge section), `docs/REFERENCE.md`
- [x] 3.2 `changelog.d/fix-72.md`
