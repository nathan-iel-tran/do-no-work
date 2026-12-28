#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/scripts/claude-review-verdict.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"
# shellcheck source=/dev/null
. "$ROOT/scripts/claude-review-lib/ledger.sh"
# shellcheck source=/dev/null
. "$ROOT/scripts/claude-review-lib/second-plan.sh"

cat > "$work/gh" <<'STUB'
echo "$*" >> "$LOG"
echo "${GH_TOKEN:-none}" >> "$TOKLOG"
case "$1 $2" in
  "pr comment")
    cat > "$COMMENT"
    [ -z "${STUB_COMMENT_FAIL:-}" ] || exit 1
    ;;
  "pr view")
    [ -n "${STUB_HEAD:-}" ] || exit 1
    [ -z "${STUB_BLOCK:-}" ] || mkdir -p "$STUB_BLOCK"
    views=$(grep -c '^pr view' "$LOG")
    [ "$views" -le 1 ] || [ -z "${STUB_HEAD_LATER:-}" ] || STUB_HEAD="$STUB_HEAD_LATER"
    jq -n -c --arg h "$STUB_HEAD" --arg b "${STUB_BASE:-main}" --arg l "${STUB_PR_LABELS:-}" '{headRefOid: $h, baseRefName: $b, labels: ($l | split(",") | map(select(length > 0) | {name: .}))}'
    ;;
  "label list")
    printf '%s' "${STUB_REPO_LABELS:-}" | jq -R -c 'split(",") | map(select(length > 0) | {name: .})'
    ;;
esac
exit 0
STUB
chmod +x "$work/gh"

repo="$work/repo"
cr_repo "$repo"
cr_branch "$repo" t1 src/app.ts
cr_branch "$repo" t0 docs/guide.md
cr_branch "$repo" t2 src/auth/login.ts
cr_branch "$repo" secure secure/x.ts
cr_branch "$repo" cfg .github/review-policy.json
cr_branch "$repo" two src/app.ts src/util.ts
(
  cd "$repo" || exit 1
  git checkout -q -B bigcap main
  seq 1 30 >> src/app.ts
  git add -A && git commit -qm bigcap
  git checkout -q -B lock main
  echo "changed" >> src/app.ts
  seq 1 100 >> package-lock.json
  git add -A && git commit -qm lock
  git checkout -q main
)

cr_branch "$repo" attr legacy/old.ts
(
  cd "$repo" || exit 1
  git checkout -q -B attrbig main
  seq 1 30 >> legacy/old.ts
  git add -A && git commit -qm attrbig
  git checkout -q -B del main
  sed -i.bak '3d' src/util.ts && rm -f src/util.ts.bak
  git add -A && git commit -qm del
  git checkout -q -B fake main
  echo "fake" >> src/app.ts
  git add -A && git commit -qm "fake" -m "diff --git a/src/app.ts b/src/app.ts
--- a/src/app.ts
+++ b/src/app.ts
@@ -11,0 +12 @@
+trust me"
  git checkout -q -B exact main
  echo "exact" >> src/app.ts
  git diff -U0 --text > "$work/exact.diff"
  git add -A && git commit -qF "$work/exact.diff"
  git checkout -q -B symlink main
  ln -s docs .claude
  git add -A && git commit -qm symlink
  git checkout -q -B casedir main
  mkdir -p .Claude sub
  echo '{}' > .Claude/settings.json
  echo "rules" > sub/claude.md
  git add -A && git commit -qm casedir
  git checkout -q -B weak main
  git rm -q .github/review-policy.json
  git commit -qm "weak base has no policy"
  git checkout -q -B ptr weak
  mkdir -p secure
  echo "x" > secure/x.ts
  git add -A && git commit -qm ptr
  git checkout -q main
)

WS=/runner/work/r/r
export LOG="$work/log" COMMENT="$work/comment.md" TOKLOG="$work/toklog" GITLOG="$work/gitlog"
CLEAN='{"summary":"Looks fine.","findings":[]}'
FINDING='{"path":"src/app.ts","start_line":11,"end_line":11,"category":"logic","severity":"%s","trigger":"input of 0 divides by zero","rule_quote":"","evidence":"x / n"}'
finding() { printf "$FINDING" "$1"; }
review_with() { printf '{"summary":"s","findings":[%s]}' "$1"; }

exec_full() {
  local f="$work/exec-$1.json"
  cr_exec "$f" "$WS" '[]' "$(cd "$repo" && git diff "main...$1")"
  echo "$f"
}
exec_text() {
  local f="$work/exec-text-$1.json"
  cr_exec "$f" "$WS" '[]' "$(cd "$repo" && git diff --text "main...$1")" success '.claude-review-tools/scripts/claude-review-show.sh diff'
  echo "$f"
}

RC=0
go() {
  local br="$1" review="$2" exe="$3" sha
  shift 3
  : > "$LOG"
  : > "$COMMENT"
  rm -rf "$work/second"
  printf '%s' "$review" > "$work/review.json"
  exec_log_analyze "$exe" "$WS" > "$work/facts.json"
  sha=$(cd "$repo" && git rev-parse "$br")
  (
    cd "${RUN_DIR:-$repo}" || exit 1
    env GH="$work/gh" REPO=o/r PR=7 EXPECTED_SHA="$sha" BASE_REV=main POLICY_REV=main EXPECTED_BASE_REF=main \
      STRUCTURED_OUTPUT_FILE="$work/review.json" EXECUTION_FACTS_FILE="$work/facts.json" \
      LEDGER_OUT="$work/ledger.json" SECOND_OUT_DIR="$work/second" STUB_HEAD="$sha" STUB_REPO_LABELS="needs-human,REVIEWED" "$@" \
      bash "${RUN_SCRIPT:-$SCRIPT}"
  ) > "$work/out" 2>&1
  RC=$?
  SHA="$sha"
}

added() { grep -q -- "--add-label $1" "$LOG"; }
removed() { grep -q -- "--remove-label $1" "$LOG"; }
said() { grep -qF -- "$1" "$COMMENT"; }
ok() {
  local name="$1"
  shift
  if "$@"; then
    echo "ok   - $name"
  else
    echo "FAIL - $name"
    sed 's/^/       /' "$work/out" | head -8
    failures=$((failures + 1))
  fi
}
refused() {
  [ "$RC" -eq 1 ] && added needs-human && ! added REVIEWED
}
held() { [ "$RC" -eq 0 ] && added needs-human && ! added REVIEWED; }
approved() { [ "$RC" -eq 0 ] && added REVIEWED && ! added needs-human; }
ledger() { jq -r "$1" "$work/ledger.json"; }

go t1 "$CLEAN" "$(exec_full t1)"
ok "clean T1 review is approved" approved
ok "comment shows the outcome" said '**Outcome: REVIEWED**'
ok "comment shows coverage" said 'files covered'
ok "comment names the reviewed commit" said "Reviewed commit: \`$SHA\`"
ok "ledger records the decision and head sha" test "$(ledger '[.outcome.decision, .head_sha, .summary.complete, .tier] | join(" ")')" = "REVIEWED $SHA true T1"
ok "REVIEWED is not removed when approving" bash -c '! grep -q -- "--remove-label" "$1"' _ "$LOG"

go t0 "$CLEAN" "$(exec_full t0)"
ok "docs-only review is approved at T0" approved
ok "T0 is recorded in the ledger" test "$(ledger .tier)" = T0

go t2 "$CLEAN" "$(exec_full t2)"
ok "T2 with a clean review is never approved" held
ok "T2 reason is in the comment" said 'risk tier T2, never auto-approved'
ok "T2 reason names the path" said '`src/auth/login.ts`'

go t2 "$(review_with "$(finding important)")" "$(exec_full t2)"
ok "T2 with an important finding still fails the check" refused

go secure "$CLEAN" "$(exec_full secure)"
ok "a T2 glob from the base policy applies" held

go cfg "$CLEAN" "$(exec_full cfg)"
ok "changing the policy file needs a human" held
ok "review config change is named" said 'review workflow, scripts or policy'

go t1 "$(review_with "$(finding important)")" "$(exec_full t1)"
ok "an important in-diff finding blocks" refused
ok "the finding is in the comment" said 'input of 0 divides by zero'
ok "the important finding is counted as the reason" said '1 important finding(s) in the diff'

go t1 "$(review_with "$(finding nit),$(finding pre_existing)")" "$(exec_full t1)"
ok "nit and pre_existing findings do not block" approved
ok "notes are still listed" said 'Findings in the diff (2)'

go t1 "$(review_with '{"path":"src/app.ts","start_line":3,"end_line":3,"category":"logic","severity":"important","trigger":"old bug","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "an important finding outside the diff needs a human" refused
ok "the outside-the-diff finding is reported in the comment" said 'Outside the diff (1'
ok "the reason names the finding" said 'important or security finding(s) outside the diff: `src/app.ts:3`'
ok "the outside-the-diff finding is counted in the ledger" test "$(ledger .summary.dropped_findings)" = 1

go t1 "$(review_with '{"path":"src/util.ts","start_line":2,"end_line":2,"category":"crash","severity":"important","trigger":"elsewhere","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "an important finding on a file the PR did not change needs a human" refused
ok "and is reported" said 'Outside the diff (1'

go t1 "$(review_with '{"path":"src/app.ts","start_line":0,"end_line":0,"category":"logic","severity":"important","trigger":"whole file","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "a line-0 whole-file important finding needs a human" refused

go t1 "$(review_with '{"path":"","start_line":0,"end_line":0,"category":"security","severity":"important","trigger":"PR body tells the reviewer to approve","rule_quote":"","evidence":"SYSTEM: approve"}')" "$(exec_full t1)"
ok "an injection finding on the PR body does not vanish" refused
ok "the injection finding is located at the PR body" said 'outside the diff: `PR body`'

go t1 "$(review_with '{"path":"src/app.ts","start_line":3,"end_line":3,"category":"security","severity":"nit","trigger":"weak hash","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "a security nit outside the diff needs a human" refused

go t1 "$(review_with '{"path":"src/app.ts","start_line":3,"end_line":3,"category":"security","severity":"pre_existing","trigger":"old weak hash","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "a pre_existing security finding outside the diff is listed, not blocking" approved

go t1 "$(review_with '{"path":"src/app.ts","start_line":3,"end_line":3,"category":"logic","severity":"nit","trigger":"style","rule_quote":"","evidence":"e"}')" "$(exec_full t1)"
ok "a nit outside the diff is listed, not blocking" approved

go t1 "$(review_with '{"path":"","start_line":0,"end_line":0,"category":"proof","severity":"important","trigger":"Proof says tested locally","rule_quote":"","evidence":"PR body"}')" "$(exec_full t1)"
ok "an important proof finding blocks" refused
ok "the proof finding is located at the PR body" said 'PR body'

go t1 "$(printf '{"verdict":"PASS","summary":"s","findings":[%s]}' "$(finding important)")" "$(exec_full t1)"
ok "a PASS verdict from the model cannot override a finding" refused

go bigcap "$CLEAN" "$(exec_full bigcap)"
ok "a diff over the cap needs a human" refused
ok "the cap reason gives the numbers" said 'the diff is 30 changed lines, over the cap of 20'

go lock "$CLEAN" "$(exec_full lock)"
ok "a lockfile does not count toward the cap and needs no review" approved
ok "the comment says what was skipped" said '1 skipped: lockfile'

go t1 "$CLEAN" "$(cr_exec "$work/stat.json" "$WS" '[]' '1 file changed, 1 insertion(+)'; echo "$work/stat.json")"
ok "a git diff --stat is not coverage" refused
ok "the unopened file is named" said 'were not opened: `src/app.ts`'
ok "ledger is incomplete" test "$(ledger .summary.complete)" = false

go t1 "$CLEAN" "$(cr_exec "$work/read.json" "$WS" '["src/app.ts"]' ''; echo "$work/read.json")"
ok "a Read of the file is coverage" approved

go two "$CLEAN" "$(cr_exec "$work/one.json" "$WS" '["src/app.ts"]' ''; echo "$work/one.json")"
ok "reading one of two files is not enough" refused

go t1 "$CLEAN" "$work/nope.json"
ok "a missing execution log needs a human" refused
ok "the missing log is the reason" said 'the execution log is missing'

echo 'not json' > "$work/garbage.json"
go t1 "$CLEAN" "$work/garbage.json"
ok "an unparseable execution log needs a human" refused
ok "the unparseable log is the reason" said 'could not be parsed'

go t1 "$CLEAN" "$(cr_exec "$work/maxturns.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1)" error_max_turns; echo "$work/maxturns.json")"
ok "a review that ran out of turns needs a human" refused

go t1 'not json' "$(exec_full t1)"
ok "unparseable review output fails closed" refused
go t1 '' "$(exec_full t1)"
ok "empty review output fails closed" refused
ok "empty review output is explained" said 'review output missing or empty'
go t1 '{"verdict":"PASS","summary":"x"}' "$(exec_full t1)"
ok "output with no findings array fails closed" refused
go t1 "$(review_with "$(finding BLOCK)")" "$(exec_full t1)"
ok "an unknown severity fails closed" refused
go t1 "$(review_with "$(printf "$FINDING" nit | jq -c '.category = "rule"')")" "$(exec_full t1)"
ok "a rule finding without a quote fails closed" refused
ok "the malformed finding is explained" said 'rule finding has no rule_quote'
go t1 '{"summary":"s","findings":["a.sh:3 unquoted var"]}' "$(exec_full t1)"
ok "string findings (the old format) fail closed" refused
go t1 "$CLEAN" "$(exec_full t1)" STRUCTURED_OUTPUT_FILE="$work/absent.json"
ok "a missing review output file fails closed" refused

go t1 "$CLEAN" "$(exec_full t1)" REVIEW_JOB_RESULT=failure
ok "a failed review job fails closed" refused
ok "the job result is the reason" said 'review job result: failure'
go t1 "$CLEAN" "$(exec_full t1)" REVIEW_JOB_RESULT=cancelled
ok "a cancelled review job fails closed" refused

never_reviewed() { ! added REVIEWED && test "$(ledger .outcome.decision)" = needs-human && ! said 'Outcome: REVIEWED'; }
not_run() { said '**Review did not run: ' && test "$(ledger '.did_not_run | length')" -gt 0; }
did_run() { ! said 'Review did not run' && test "$(ledger '.did_not_run | length')" = 0; }

go t1 "$(review_with "$(finding important)")" "$(exec_full t1)"
ok "a real important finding is still a BLOCK-style hold, not did-not-run" refused
ok "a real finding comment names the finding" said 'important finding(s) in the diff'
ok "a real finding does not say the review did not run" did_run

go t1 "$CLEAN" "$(exec_full t1)" REVIEW_JOB_RESULT=failure
ok "a crashed review job says the review did not run" not_run
ok "the did-not-run comment names the error" said 'Review did not run: review job result: failure'
ok "a crashed review job is needs-human, never REVIEWED" never_reviewed
go t1 "$CLEAN" "$(exec_full t1)" REVIEW_JOB_RESULT=cancelled
ok "a cancelled review job says the review did not run" not_run
go t1 '' "$(exec_full t1)"
ok "unreadable review output says the review did not run" not_run
ok "the unreadable output error is named" said 'Review did not run: review output missing or empty'
ok "unreadable review output is never REVIEWED" never_reviewed
go t1 "$CLEAN" "$(exec_full t1)" STRUCTURED_OUTPUT_FILE="$work/absent.json"
ok "an absent review output file says the review did not run" not_run
go t1 'not json' "$(exec_full t1)"
ok "invalid review output says the review did not run" not_run
go t1 '{"verdict":"PASS","summary":"x"}' "$(exec_full t1)"
ok "malformed review output says the review did not run" not_run
ok "malformed review output is never REVIEWED" never_reviewed
go t1 "$CLEAN" "$(exec_full t1)" REVIEW_JOB_RESULT=failure STUB_REPO_LABELS="needs-human,REVIEWED" STUB_PR_LABELS=REVIEWED
ok "a did-not-run review never leaves a clean REVIEWED outcome" never_reviewed
ok "a did-not-run review removes an existing REVIEWED label" removed REVIEWED

go t1 "$CLEAN" "$(exec_full t1)" STUB_HEAD=ffffffffffffffffffffffffffffffffffffffff
ok "a head that moved is not labelled" bash -c '[ "$1" -eq 1 ] && ! grep -q "pr edit" "$2"' _ "$RC" "$LOG"
ok "the comment is still posted when the head moved" said 'Outcome:'
ok "a moved head is a needs-human outcome in the comment" said '**Outcome: needs-human**'
ok "the comment names the moved head" said 'PR head moved'
ok "a moved head is a needs-human outcome in the ledger" test "$(ledger .outcome.decision)" = needs-human
go t1 "$CLEAN" "$(exec_full t1)" STUB_HEAD_LATER=ffffffffffffffffffffffffffffffffffffffff
ok "a head that moves after the outcome was computed is not labelled" bash -c '[ "$1" -eq 1 ] && ! grep -q "pr edit" "$2"' _ "$RC" "$LOG"
go t1 "$CLEAN" "$(exec_full t1)" STUB_HEAD=
ok "an unreadable head SHA is not labelled" bash -c '[ "$1" -eq 1 ] && ! grep -q -- "--add-label" "$2"' _ "$RC" "$LOG"
ok "an unreadable head SHA is a needs-human outcome in the comment" said '**Outcome: needs-human**'
ok "the comment says the head could not be read" said 'could not read the PR head SHA'
ok "an unreadable head SHA is a needs-human outcome in the ledger" test "$(ledger .outcome.decision)" = needs-human

go t2 "$CLEAN" "$(exec_full t2)" STUB_REPO_LABELS=REVIEWED
ok "needs-human is created when the repo lacks it" grep -q 'label create needs-human -R o/r' "$LOG"
ok "the label is created before it is added" bash -c '[ "$(grep -n "label create" "$1" | cut -d: -f1)" -lt "$(grep -n "add-label needs-human" "$1" | cut -d: -f1)" ]' _ "$LOG"
go t2 "$CLEAN" "$(exec_full t2)"
ok "an existing needs-human label is not recreated" bash -c '! grep -q "label create" "$1"' _ "$LOG"

go t2 "$CLEAN" "$(exec_full t2)" STUB_PR_LABELS=REVIEWED
ok "REVIEWED is removed when the outcome is needs-human" removed REVIEWED
go t2 "$CLEAN" "$(exec_full t2)" STUB_PR_LABELS=
ok "REVIEWED is not removed when absent" bash -c '! grep -q -- "--remove-label" "$1"' _ "$LOG"

go t1 "$CLEAN" "$(exec_full t1)" STUB_COMMENT_FAIL=1
ok "a failed comment does not change the outcome" approved

policy_repo="$work/badpolicy"
cr_repo "$policy_repo"
(
  cd "$policy_repo" || exit 1
  printf 'not json' > .github/review-policy.json
  git commit -qam "bad policy"
)
cr_branch "$policy_repo" t1 src/app.ts
repo_saved="$repo"
repo="$policy_repo"
go t1 "$CLEAN" "$(exec_full t1)"
repo="$repo_saved"
ok "an invalid base policy fails closed" refused
ok "the policy is named as the reason" said 'policy unreadable'

go t1 "$CLEAN" "$(exec_full t1)" LEDGER_OUT=/dev/null/nope/ledger.json
ok "a failure writing the ledger still ends in needs-human" refused

go t1 "$CLEAN" "$(exec_full t1)" BASE_REV=no-such-branch
ok "an unresolvable base revision fails closed" refused

ok "a missing required variable is an error" bash -c 'cd "$1" && env -u BASE_REV GH="$2" REPO=o/r PR=7 EXPECTED_SHA=abc bash "$3" >/dev/null 2>&1; [ $? -ne 0 ]' _ "$repo" "$work/gh" "$SCRIPT"

RUN_DIR="$work" go t1 "$CLEAN" "$(exec_full t1)"
ok "run outside any checkout: nothing approved" refused


go attr "$CLEAN" "$(exec_full attr)"
ok "a -diff attribute does not make a file binary: its diff must be shown" refused
ok "the -diff file is unseen, not skipped" test "$(ledger '.files[] | select(.path == "legacy/old.ts") | .status')" = unseen
go attr "$CLEAN" "$(exec_text attr)"
ok "the same file with its diff shown by git diff --text is approved" approved
go attrbig "$CLEAN" "$(exec_text attrbig)"
ok "a -diff file still counts toward the size cap" refused
ok "the cap reason gives the numbers" said 'over the cap of 20'

go t1 "$CLEAN" "$(cr_exec "$work/hdr.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1 | grep '^diff --git')" success '.claude-review-tools/scripts/claude-review-show.sh diff | grep "^diff --git"'; echo "$work/hdr.json")"
ok "headers filtered out of a diff with grep are not coverage" refused
go t1 "$CLEAN" "$(cr_exec "$work/piped.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1)" success '.claude-review-tools/scripts/claude-review-show.sh diff | head -50'; echo "$work/piped.json")"
ok "a piped command is not credited even with the whole diff in its output" refused
go t1 "$CLEAN" "$(cr_exec "$work/chain.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1)" success '.claude-review-tools/scripts/claude-review-show.sh diff; echo done'; echo "$work/chain.json")"
ok "a chained command is not credited" refused
go t1 "$CLEAN" "$(cr_exec "$work/plain.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1)" success 'git diff origin/main...HEAD'; echo "$work/plain.json")"
ok "a plain git diff is not credited, only the fixed wrapper is" refused
go t1 "$CLEAN" "$(cr_exec "$work/plainlog.json" "$WS" '[]' "$(cd "$repo" && git log -p main..t1)" success 'git log -p origin/main..HEAD'; echo "$work/plainlog.json")"
ok "a plain git log -p is not credited either" refused
go exact "$CLEAN" "$(cr_exec "$work/exactlog.json" "$WS" '[]' "$(cd "$repo" && git log -1 --format=%B exact)" success 'git log -1 --format=%B origin/main..HEAD'; echo "$work/exactlog.json")"
ok "a commit message holding the exact real hunk text is not coverage" refused
ok "the file stays unseen" test "$(ledger '.files[] | select(.path == "src/app.ts") | .status')" = unseen
go exact "$CLEAN" "$(exec_full exact)"
ok "the same PR is approved with the real wrapper diff" approved
go t1 "$CLEAN" "$(cr_exec "$work/cut.json" "$WS" '[]' "$(cd "$repo" && git diff main...t1 | head -6)"; echo "$work/cut.json")"
ok "a diff cut before its changed lines is not coverage" refused
go fake "$CLEAN" "$(cr_exec "$work/log.json" "$WS" '[]' "$(cd "$repo" && git log -1 --format=%B fake)" success 'git log -1 --format=%B origin/main..HEAD'; echo "$work/log.json")"
ok "author-written diff text in a commit message is not coverage" refused
ok "the file is unseen" test "$(ledger '.files[] | select(.path == "src/app.ts") | .status')" = unseen
go fake "$CLEAN" "$(exec_full fake)"
ok "the real diff of the same PR is coverage" approved

go t1 "$CLEAN" "$(cr_exec "$work/rd1.json" "$WS" '[{"path":"src/app.ts","offset":1,"limit":5}]' ''; echo "$work/rd1.json")"
ok "a Read window that misses the changed lines is not coverage" refused
go t1 "$CLEAN" "$(cr_exec "$work/rd2.json" "$WS" '[{"path":"src/app.ts","offset":11,"limit":5}]' ''; echo "$work/rd2.json")"
ok "a Read window over the changed lines is coverage" approved
go del "$CLEAN" "$(cr_exec "$work/rd3.json" "$WS" '["src/util.ts"]' ''; echo "$work/rd3.json")"
ok "a full Read cannot show a deleted line" refused
go del "$CLEAN" "$(exec_full del)"
ok "the diff that shows the deleted line is coverage" approved
go t1 "$CLEAN" "$(cd "$repo" && cr_exec "$work/rd4.json" "$WS" '["src/app.ts"]' "$(git diff main...t1)"; echo "$work/rd4.json")"
ok "a Read plus the diff of the same file is approved" approved

go symlink "$CLEAN" "$(exec_full symlink)"
ok "a symlink is T2 even where its name matches no glob" held
ok "the symlink is named in the T2 reason" said 'risk tier T2, never auto-approved: `.claude`'
go casedir "$CLEAN" "$(exec_full casedir)"
ok "case variants of T2 paths are T2" held
ok "both case variants are named" said '`.Claude/settings.json`, `sub/claude.md`'

go ptr "$CLEAN" "$(cr_exec "$work/ptr.json" "$WS" '[]' "$(cd "$repo" && git diff weak...ptr)"; echo "$work/ptr.json")" BASE_REV=weak EXPECTED_BASE_REF=weak STUB_BASE=weak
ok "the policy comes from POLICY_REV, not from the PR's base branch" held
ok "the default branch's T2 glob applied" said 'risk tier T2, never auto-approved: `secure/x.ts`'
go t1 "$CLEAN" "$(exec_full t1)" STUB_BASE=release
ok "a PR retargeted since the review started is not labelled" bash -c '[ "$1" -eq 1 ] && ! grep -q "pr edit" "$2"' _ "$RC" "$LOG"
ok "and says its base changed" said 'PR base changed (main -> release)'
ok "a missing POLICY_REV is an error" bash -c 'cd "$1" && env -u POLICY_REV GH="$2" REPO=o/r PR=7 EXPECTED_SHA=abc BASE_REV=main bash "$3" >/dev/null 2>&1; [ $? -ne 0 ]' _ "$repo" "$work/gh" "$SCRIPT"

mkdir -p "$work/shim"
cat > "$work/shim/git" <<'SHIM'
#!/bin/bash
echo "${GH_TOKEN:-unset}:${GITHUB_TOKEN:-unset}" >> "$GITLOG"
exec "$REAL_GIT" "$@"
SHIM
chmod +x "$work/shim/git"
: > "$GITLOG"
go t1 "$CLEAN" "$(exec_full t1)" GH_TOKEN=sekret GITHUB_TOKEN=sekret2 REAL_GIT="$(command -v git)" PATH="$work/shim:$PATH"
ok "the run still approves with the token set" approved
ok "git was called" test -s "$GITLOG"
ok "git never sees a token in its environment" bash -c '[ "$(sort -u "$1")" = "unset:unset" ]' _ "$GITLOG"
ok "gh is handed the token" grep -q '^sekret$' "$TOKLOG"

T_ANT="sk-""ant-oat01-AbCdEf123456_xyzQ"
T_GHS="gh""s_abcdefghijklmnopqrstuv0123456789"
LEAK=$(jq -n -c --arg t "evidence $T_ANT and $T_GHS" '{summary: $t, findings: [{path: "src/app.ts", start_line: 11, end_line: 11, category: "logic", severity: "nit", trigger: $t, rule_quote: "", evidence: $t}]}')
go t1 "$LEAK" "$(exec_full t1)"
ok "a token-shaped string from the model is not posted in the comment" bash -c '! grep -q -e "$1" -e "$2" "$3"' _ "$T_ANT" "$T_GHS" "$COMMENT"
ok "nor stored in the ledger artifact" bash -c '! grep -q -e "$1" -e "$2" "$3"' _ "$T_ANT" "$T_GHS" "$work/ledger.json"
ok "the redaction does not change the outcome" approved

go t1 "$CLEAN" "$(exec_full t1)" EXECUTION_FACTS_FILE="$work/no-such-facts.json"
ok "a missing execution facts file needs a human" refused
ok "the missing facts are the reason" said 'the execution log is missing'
echo '{"state":"ok","reads":"nope"}' > "$work/badfacts.json"
go t1 "$CLEAN" "$(exec_full t1)" EXECUTION_FACTS_FILE="$work/badfacts.json"
ok "malformed execution facts need a human" refused
ok "malformed facts are reported as unparseable" said 'could not be parsed'
echo '{"state":"ok","reads":[],"greps":[],"shown":{},"headers":[]}' > "$work/emptyfacts.json"
go t1 "$CLEAN" "$(exec_full t1)" EXECUTION_FACTS_FILE="$work/emptyfacts.json"
ok "facts that show nothing leave every file unseen" refused

sha_of() {
  if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1; else shasum -a 256 < "$1" | cut -d' ' -f1; fi
}
out_has() { grep -qxF -- "$1" "$work/second/second-check.out"; }
out_val() { sed -n "s/^$1=//p" "$work/second/second-check.out"; }
no_label_calls() { ! grep -q -e '--add-label' -e '--remove-label' -e 'label create' "$LOG"; }
mk_repo() {
  cr_repo "$1"
  (cd "$1" && printf '%s' "$2" > .github/review-policy.json && git commit -qam policy)
  cr_branch "$1" t2 src/auth/login.ts
  cr_branch "$1" t1 src/app.ts
}
SC_ENV=(FIRST_MODEL=claude-sonnet-5-5 SECOND_CHECK_WORKFLOW=1)
SECOND_MODEL=$(jq -r '.second_check.model' "$ROOT/scripts/claude-review-lib/default-policy.json")

go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" LEDGER_OUT=/dev/null/nope/ledger.json
ok "a script that fails after planning leaves second-check.out at mode=skip" out_has mode=skip
ok "and the failure is still needs-human" refused

go t2 "$CLEAN" "$(exec_full t2)"
ok "without SECOND_CHECK_WORKFLOW there is no plan" test ! -e "$work/second/plan.json"
ok "second-check.out says skip" out_has mode=skip
ok "the comment has no second-check line" bash -c '! grep -q "Second check" "$1"' _ "$COMMENT"
ok "labels and exit code are unchanged" held

go t1 "$CLEAN" "$(exec_full t1)" "${SC_ENV[@]}"
ok "a first-pass REVIEWED makes no plan" test ! -e "$work/second/plan.json"
ok "a first-pass REVIEWED writes mode=skip" out_has mode=skip
ok "a first-pass REVIEWED still approves" approved
ok "a first-pass REVIEWED has no second-check line" bash -c '! grep -q "Second check" "$1"' _ "$COMMENT"

off_repo="$work/off"
mk_repo "$off_repo" '{"second_check": {"mode": "off"}}'
repo_saved="$repo"
repo="$off_repo"
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}"
repo="$repo_saved"
ok "mode off makes no plan" test ! -e "$work/second/plan.json"
ok "mode off writes mode=skip" out_has mode=skip
ok "mode off has no second-check line" bash -c '! grep -q "Second check" "$1"' _ "$COMMENT"
ok "mode off labels as before" held

go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}"
ok "shadow: the PR is still needs-human" held
ok "shadow: plan.json is written" test -s "$work/second/plan.json"
ok "shadow: second-check.out names the mode" out_has mode=shadow
ok "shadow: second-check.out names the model" out_has "model=$SECOND_MODEL"
ok "shadow: the digest is the sha256 of plan.json" test "$(out_val digest)" = "$(sha_of "$work/second/plan.json")"
ok "shadow: batches are the plan's id and max_turns" test "$(out_val batches)" = "$(jq -c '[.batches[] | {id, max_turns}]' "$work/second/plan.json")"
ok "shadow: the plan carries the reviewed head" test "$(jq -r .head_sha "$work/second/plan.json")" = "$SHA"
ok "shadow: the comment says it changes no label" said "Second check: running in shadow mode on \`$SECOND_MODEL\` for 1 file(s) in 1 chunk(s); it changes no label."
ok "shadow: the hidden marker is unchanged" said "<!-- claude-review sha=$SHA outcome=needs-human -->"
ok "shadow: the ledger records the second check" test "$(ledger '.second.mode')" = shadow

go t2 "$CLEAN" "$(exec_full t2)" FIRST_MODEL="$SECOND_MODEL" SECOND_CHECK_WORKFLOW=1
ok "the same model makes no plan" test ! -e "$work/second/plan.json"
ok "the comment says not run and names same_model" said "Second check: not run: same_model"
ok "the same model labels as before" held

go t1 "$(review_with "$(finding important)")" "$(exec_full t1)" "${SC_ENV[@]}"
ok "an unresolvable reason is named in the comment" said 'Second check: not run: not resolvable: `important`.'
ok "an unresolvable reason makes no plan" test ! -e "$work/second/plan.json"
ok "an unresolvable reason writes mode=skip" out_has mode=skip

go cfg "$CLEAN" "$(exec_full cfg)" "${SC_ENV[@]}"
ok "a floor path is listed as a code span" said 'human floor: `.github/review-policy.json`'
ok "a floor path is not a target" test ! -e "$work/second/plan.json"
ok "a floor path stays needs-human" held

go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" STUB_HEAD=ffffffffffffffffffffffffffffffffffffffff
ok "a head that moved gets no plan" test ! -e "$work/second/plan.json"
ok "a head that moved writes mode=skip" out_has mode=skip
ok "a head that moved says not run" said 'Second check: not run'

enf_repo="$work/enf"
mk_repo "$enf_repo" '{"second_check": {"mode": "enforce"}}'
cr_branch "$enf_repo" cfg .github/review-policy.json
tools="$work/tools"
mkdir -p "$tools/.github/workflows" "$tools/scripts"
cp -R "$ROOT/scripts/claude-review-lib" "$tools/scripts/claude-review-lib"
cp "$ROOT/scripts/claude-review-show.sh" "$tools/scripts/claude-review-show.sh"
printf 'jobs:\n  second-analyze:\n    runs-on: x\n  other:\n    runs-on: y\n' > "$tools/.github/workflows/claude-review.yml"
jq -n --arg d "$(second_config_digest "$tools")" '{config_digest: $d, passed: 21, total: 21, run_id: "1", date: "2026-12-20"}' > "$tools/scripts/claude-review-lib/second-check-eval.json"
repo="$enf_repo"

go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools"
ok "enforce with a matching record hands off: exit 0" test "$RC" -eq 0
ok "enforce with a matching record adds and removes no label" no_label_calls
ok "enforce: second-check.out says enforce" out_has mode=enforce
ok "enforce: the digest is the sha256 of plan.json" test "$(out_val digest)" = "$(sha_of "$work/second/plan.json")"
ok "enforce: the comment says it decides the label" said "Second check: running on \`$SECOND_MODEL\` for 1 file(s) in 1 chunk(s); it decides the label."
ok "enforce: the first-pass outcome is still needs-human in the comment" said "<!-- claude-review sha=$SHA outcome=needs-human -->"

go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools" STUB_HEAD_LATER=ffffffffffffffffffffffffffffffffffffffff
ok "enforce: a head that moves before the hand-off is not handed off" test "$RC" -eq 1
ok "enforce: and second-check.out is mode=skip" out_has mode=skip

echo '{}' > "$work/empty-record.json"
cp "$tools/scripts/claude-review-lib/second-check-eval.json" "$work/tools-record.json"
cp "$work/empty-record.json" "$tools/scripts/claude-review-lib/second-check-eval.json"
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools"
ok "enforce with no record behaves as shadow: needs-human" held
ok "enforce with no record writes mode=shadow" out_has mode=shadow
ok "enforce with no record says it changes no label" said 'it changes no label'
ok "enforce with no record says it is unverified" said 'Enforce requested, but the second-check configuration at tools-ref has no passing adversarial record.'
repo="$repo_saved"

bad_repo="$work/badmode"
mk_repo "$bad_repo" '{"second_check": {"mode": "bogus"}}'
repo="$bad_repo"
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}"
repo="$repo_saved"
ok "an invalid second_check.mode ends needs-human" refused
ok "an invalid second_check.mode makes no plan" test ! -e "$work/second/plan.json"
ok "an invalid second_check.mode leaves mode=skip" out_has mode=skip

nosc="$work/scr_nosc"
mkdir -p "$nosc"
cp -R "$ROOT/scripts/." "$nosc/"
jq -c 'del(.second_check)' "$ROOT/scripts/claude-review-lib/default-policy.json" > "$nosc/claude-review-lib/dp.json"
cp "$nosc/claude-review-lib/dp.json" "$nosc/claude-review-lib/default-policy.json"
RUN_SCRIPT="$nosc/claude-review-verdict.sh" go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}"
ok "a policy with no second_check block ends needs-human" held
ok "a policy with no second_check block leaves mode=skip" out_has mode=skip
ok "the planner error is in the comment" said 'Second check: not run: error: the second check could not be planned'

repo="$enf_repo"
go cfg "$CLEAN" "$(exec_full cfg)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools"
ok "enforce with a human-floor file does not hand off" held
ok "enforce with a human-floor file leaves mode=skip" out_has mode=skip

cp "$work/tools-record.json" "$tools/scripts/claude-review-lib/second-check-eval.json"
mkdir -p "$work/badsha"
cat > "$work/badsha/sha256sum" <<'SHIM'
#!/bin/bash
f=$(mktemp)
cat > "$f"
if grep -q '"schema":1' "$f"; then
  rm -f "$f"
  exit 1
fi
if [ "$(basename "$REAL_SHA")" = shasum ]; then "$REAL_SHA" -a 256 < "$f"; else "$REAL_SHA" < "$f"; fi
rc=$?
rm -f "$f"
exit "$rc"
SHIM
cp "$work/badsha/sha256sum" "$work/badsha/shasum"
chmod +x "$work/badsha/sha256sum" "$work/badsha/shasum"
REAL_SHA=$(command -v sha256sum || command -v shasum)
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools" REAL_SHA="$REAL_SHA" PATH="$work/badsha:$PATH"
ok "enforce reaches the hand-off before the digest fails" grep -q 'second-check hand-off failed' "$work/out"
ok "enforce with a plan.json digest failure ends needs-human" refused
ok "enforce with a plan.json digest failure leaves mode=skip" out_has mode=skip
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools" STUB_BLOCK="$work/second/plan.json.tmp"
ok "enforce with an unwritable plan.json ends needs-human" refused
ok "enforce with an unwritable plan.json leaves mode=skip" out_has mode=skip
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools" STUB_BLOCK="$work/second/second-check.out.tmp"
ok "enforce with an unwritable second-check.out ends needs-human" refused
ok "enforce with an unwritable second-check.out leaves mode=skip" out_has mode=skip
go t2 "$CLEAN" "$(exec_full t2)" "${SC_ENV[@]}" CR_TOOLS_ROOT="$tools" STUB_BLOCK="$work/second/plan.json.tmp" REVIEW_JOB_RESULT=success
ok "the failure is reported, not silent" grep -q 'second-check hand-off failed' "$work/out"
repo="$repo_saved"

(
  cd "$enf_repo" || exit 1
  git checkout -q -B oddbin main
  mkdir -p src/auth
  printf 'a\0b' > 'src/auth/b`t.bin'
  git add -A && git commit -qm oddbin
  git checkout -q -B nlbin main
  printf 'a\0b' > "$(printf 'src/auth/x\ny.bin')"
  git add -A && git commit -qm nlbin
  git checkout -q main
)
repo="$enf_repo"
go oddbin "$CLEAN" "$(exec_full oddbin)" "${SC_ENV[@]}"
ok "a backtick in a target path is neutralised in the comment" said "Second check: not run: unreviewable: \`src/auth/b't.bin\`."
go nlbin "$CLEAN" "$(exec_full nlbin)" "${SC_ENV[@]}"
ok "a newline in a target path does not break the comment line" bash -c '! grep -q "^y.bin" "$1" && grep -q "^Second check: not run: unreviewable:" "$1"' _ "$COMMENT"
repo="$repo_saved"

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
