#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RE="$REPO/scripts/review-eval/review-eval"
FX="$REPO/tests/fixtures/review-eval"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/noclones"
cp "$FX/fake-gh" "$TMP/bin/gh"
cp "$FX/fake-claude" "$TMP/bin/claude"
printf '#!/bin/bash\necho "$*" >> "$SLEEP_LOG"\n' > "$TMP/bin/fake-sleep"
chmod +x "$TMP/bin/fake-sleep"
export HOME="$TMP/home" PATH="$TMP/bin:$PATH" GH_LOG="$TMP/gh.log" SLEEP_LOG="$TMP/sleep.log" FAKE_DIR="$TMP/fx"
export REVIEW_EVAL_CLONES="$TMP/noclones"
unset FLEET_FILE REVIEW_EVAL_HOME GH CLAUDE REVIEW_EVAL_NOW REVIEW_EVAL_SLEEP

bash "$FX/build-repo.sh" "$TMP/fx" > /dev/null 2>&1
. "$TMP/fx/shas.env"
export REVIEW_EVAL_NOW="$NOW"
CLONE="$TMP/fx/clone"
INITIAL=$(git -C "$TMP/fx/src" rev-list --max-parents=0 main)

mine() { "$RE" mine --repo "$SLUG=$CLONE" "$@"; }
recall() { echo "$REVIEW_EVAL_HOME/dataset/recall/example__widget/$1.json"; }
cj() { jq -c "$2" "$(recall "$1")"; }
manifest() { jq -r "$1" "$REVIEW_EVAL_HOME/dataset/manifest/example__widget.json"; }
case_prs() { for f in "$REVIEW_EVAL_HOME"/dataset/recall/example__widget/*.json; do [ -e "$f" ] && basename "$f" .json; done | sort -n | paste -sd, -; }
precision_prs() { for f in "$REVIEW_EVAL_HOME"/dataset/precision/*.json; do [ -e "$f" ] && jq -r .pr "$f"; done | sort -n | paste -sd, -; }

out=$("$RE" --help 2>&1) && rc=0 || rc=$?
check "--help exits 0 and lists the commands" "[ $rc -eq 0 ] && printf '%s' \"\$out\" | grep -q 'mine' && printf '%s' \"\$out\" | grep -q 'sheet'"
out=$("$RE" frobnicate 2>&1) && rc=0 || rc=$?
check "unknown command exits 2" "[ $rc -eq 2 ]"
out=$("$RE" mine --help 2>&1) && rc=0 || rc=$?
check "mine --help exits 0" "[ $rc -eq 0 ] && printf '%s' \"\$out\" | grep -q -- '--max-days'"

echo "# default location"
check "the clone does not have PR 1's head before mining" "! git -C '$CLONE' cat-file -e '$H1^{commit}' 2>/dev/null"
mine > "$TMP/mine.out" 2>&1 && rc=0 || rc=$?
check "mine exits 0 with the default home" "[ $rc -eq 0 ]"
check "the dataset lands under HOME/.cache/review-eval" "[ -f '$HOME/.cache/review-eval/dataset/manifest/example__widget.json' ]"
check "mine leaves the source checkout untouched" "[ -z \"\$(git -C '$REPO' status --porcelain -- scripts/review-eval/dataset dataset 2>/dev/null)\" ] && [ ! -d '$REPO/dataset' ]"
check "the PR head was fetched from refs/pull/1/head" "git -C '$CLONE' cat-file -e '$H1^{commit}'"

export REVIEW_EVAL_HOME="$TMP/re"
echo "# recall set"
mine > "$TMP/mine.out" 2>&1 && rc=0 || rc=$?
check "mine exits 0" "[ $rc -eq 0 ]"
check "recall cases are PRs 1, 2, 5, 7, 9 and 17" "[ \"\$(case_prs)\" = '1,2,5,7,9,17' ]"
check "manifest counts 6 defects: 3 fix, 3 revert" "[ \"\$(manifest '.recall_defects')\" = 6 ] && [ \"\$(manifest '.by_kind.fix')\" = 3 ] && [ \"\$(manifest '.by_kind.revert')\" = 3 ]"
check "stats prints the totals" "'$RE' stats | grep -q 'TOTAL: repos 1, merged 24, recall cases 6, recall defects 6'"

echo "# fix to blame mapping"
check "PR 1: base is the merge base, head and merge commit recorded" "[ \"\$(cj 1 '.base_sha')\" = '\"$INITIAL\"' ] && [ \"\$(cj 1 '.head_sha')\" = '\"$H1\"' ] && [ \"\$(cj 1 '.merge_sha')\" = '\"$M1\"' ]"
check "PR 1: the fixing PR 3 gives a medium fix defect" "[ \"\$(cj 1 '.defects[0] | [.fix_pr, .kind, .confidence]')\" = '[3,\"fix\",\"medium\"]' ]"
check "PR 1: location is the buggy line 14" "[ \"\$(cj 1 '.defects[0].locations')\" = '[{\"approximate\":false,\"end_line\":14,\"path\":\"src/calc.sh\",\"start_line\":14}]' ]"
check "PR 1: description is the fix title without ticket and type" "[ \"\$(cj 1 '.defects[0].description')\" = '\"average divides by count\"' ]"
check "PR 1: days to fix is 5" "[ \"\$(cj 1 '.defects[0].days_to_fix')\" = 5 ]"
check "PR 1: size counts the 6 added lines" "[ \"\$(cj 1 '.size.changed')\" = 6 ]"
check "PR 17: a fix named by its changelog fragment is a defect with the fragment text" "[ \"\$(cj 17 '.defects[0].description')\" = '\"Tighten the share script values so empty lines are rejected.\"' ] && [ \"\$(cj 17 '.defects[0].locations[0] | [.start_line, .end_line]')\" = '[3,10]' ]"
check "the docs-only fix PR 12 is skipped" "[ \"\$(manifest '.skips.no_source_locations')\" = 1 ]"
check "an insertion-only fix (PR 13) is below the default confidence" "[ \"\$(manifest '.skips.below_min_confidence')\" = 1 ] && [ ! -f \"\$(recall 13)\" ]"
check "a fix touching 8 lines of PR 17 and 2 of PR 18 blames only PR 17" "[ \"\$(manifest '.skips.below_attribution_share')\" = 1 ] && [ ! -f \"\$(recall 18)\" ]"
check "a fix 120 days later is outside the 90 day window" "[ ! -f \"\$(recall 15)\" ]"

echo "# line remap across commits"
check "precondition: the merge commit of PR 9 has the buggy line at 9" "[ \"\$(git -C '$CLONE' show '$M9:src/drift.sh' | grep -n '^mode=' | cut -d: -f1)\" = 9 ]"
check "PR 9: the location uses the head's line 5, not the merge commit's 9" "[ \"\$(cj 9 '.defects[0].locations | map([.path, .start_line, .end_line])')\" = '[[\"src/drift.sh\",5,5]]' ]"
check "PR 9: base is the merge base before PR 10 landed" "[ \"\$(cj 9 '.base_sha')\" = '\"$X9\"' ]"

echo "# reverts"
check "PR 2: revert named in the body is a high confidence defect with the stated reason" "[ \"\$(cj 2 '.defects[0] | [.fix_pr, .kind, .confidence, .reason_stated, .description]')\" = '[4,\"revert\",\"high\",true,\"Breaks the nightly job when FEATURE is unset\"]' ]"
check "PR 2: the location is the whole reverted file" "[ \"\$(cj 2 '.defects[0].locations | map([.path, .start_line, .end_line])')\" = '[[\"src/feature.sh\",1,11]]' ]"
check "PR 5: a revert PR with an ordinary title is found by its commit subject and 'This reverts commit', no reason stated" "[ \"\$(cj 5 '.defects[0] | [.fix_pr, .kind, .reason_stated, .description]')\" = '[6,\"revert\",false,\"Reverted: feat: add other\"]' ]"
check "PR 7: a revert named only by the title (#7) resolves" "[ \"\$(cj 7 '.defects[0] | [.fix_pr, .kind, .confidence]')\" = '[8,\"revert\",\"high\"]' ]"

echo "# options"
mine --min-confidence low > "$TMP/mine.out" 2>&1
check "--min-confidence low adds the insertion-only fix as a low defect" "[ \"\$(cj 13 '.defects[0] | [.fix_pr, .confidence]')\" = '[14,\"low\"]' ]"
mine --max-days 200 > "$TMP/mine.out" 2>&1
check "--max-days 200 admits the fix 120 days later" "[ \"\$(cj 15 '.defects[0].days_to_fix')\" = 120 ]"
mine --share 20 > "$TMP/mine.out" 2>&1
check "--share 20 also blames PR 18" "[ -f \"\$(recall 18)\" ]"
mine --max-fix-lines 1 > "$TMP/mine.out" 2>&1
check "--max-fix-lines 1 skips the larger fix PRs" "[ \"\$(manifest '.skips.fix_too_large')\" -ge 1 ]"
mine > "$TMP/mine.out" 2>&1

echo "# determinism and cache"
mkdir -p "$TMP/first"
cp -R "$REVIEW_EVAL_HOME/dataset/recall" "$TMP/first/recall"
: > "$GH_LOG"
mine > "$TMP/mine.out" 2>&1
check "a rerun inside the TTL makes no pr list call" "! grep -q '^pr list' '$GH_LOG'"
check "a rerun writes byte-identical case files" "diff -r '$TMP/first/recall' '$REVIEW_EVAL_HOME/dataset/recall' > /dev/null"
check "the blame cache holds one file per fix or revert commit" "[ \$(ls '$REVIEW_EVAL_HOME'/cache/blame/example__widget | wc -l | tr -d ' ') -ge 9 ]"

echo "# precision set"
mine --precision 10 > "$TMP/mine.out" 2>&1
check "precision set holds only clean, old, human PRs: 15, 19, 20, 24" "[ \"\$(precision_prs)\" = '15,19,20,24' ]"
mine --precision 2 > "$TMP/mine.out" 2>&1
check "--precision 2 selects 2" "[ \$(precision_prs | tr ',' '\n' | wc -l | tr -d ' ') = 2 ]"
first=$(precision_prs)
mine --precision 2 > "$TMP/mine.out" 2>&1
check "the precision selection is stable" "[ \"\$(precision_prs)\" = '$first' ]"
check "a precision case has no defects and the PR body" "jq -e '.defects == [] and .set == \"precision\" and (.pr_body | type) == \"string\"' \"\$(ls '$REVIEW_EVAL_HOME'/dataset/precision/*.json | head -1)\" > /dev/null"

echo "# rate limit"
export REVIEW_EVAL_HOME="$TMP/re-quota"
export FAKE_QUOTA_REMAINING=10 FAKE_QUOTA_RESET=$((NOW + 5)) REVIEW_EVAL_SLEEP="$TMP/bin/fake-sleep"
: > "$GH_LOG"
mine > "$TMP/mine.out" 2>&1 && rc=0 || rc=$?
check "low quota with a near reset waits for the reset (7s) then mines" "[ $rc -eq 0 ] && [ \"\$(cat '$SLEEP_LOG')\" = 7 ] && grep -q 'pr list' '$GH_LOG'"
export REVIEW_EVAL_HOME="$TMP/re-quota2" FAKE_QUOTA_RESET=$((NOW + 100000))
: > "$GH_LOG"
mine > "$TMP/mine.out" 2>&1 && rc=0 || rc=$?
check "a reset beyond the wait limit exits 75 before any list call" "[ $rc -eq 75 ] && ! grep -q '^pr list' '$GH_LOG' && grep -q 'resets in' '$TMP/mine.out'"
unset FAKE_QUOTA_REMAINING FAKE_QUOTA_RESET REVIEW_EVAL_SLEEP

echo "# missing clone"
export REVIEW_EVAL_HOME="$TMP/re-none"
out=$("$RE" mine --repo example/nowhere 2>&1) && rc=0 || rc=$?
check "a repo with no clone is reported as no_clone" "[ $rc -ne 0 ] && printf '%s' \"\$out\" | grep -q 'no_clone'"

echo "# reviewer adapter"
rv() { "$RE" reviewer "file:$FX/$1"; }
check "string-findings workflow: placeholders, defaults and tools" "rv workflow-string.yml | jq -e '(.prompt | contains(\"#{{PR}} in {{REPO}}\") and contains(\"origin/{{BASE_REF}}...HEAD\") and (contains(\"\${{\") | not)) and .model == \"claude-sonnet-5-5\" and .max_turns == 20 and .allowed_tools == \"Read,Grep,Glob,Bash(git diff:*),Bash(git log:*)\" and .fenced_inputs == false and .json_schema.required == [\"verdict\",\"summary\",\"findings\"]' > /dev/null"
check "structured workflow: compact expressions, fence placeholder, turns 30" "rv workflow-structured.yml | jq -e '(.prompt | contains(\"#{{PR}} in {{REPO}}\") and contains(\"UNTRUSTED-DATA {{FENCE}} BEGIN\")) and .max_turns == 30 and .fenced_inputs == true and .json_schema.properties.findings.items.required[0] == \"path\"' > /dev/null"
out=$(rv workflow-bad-expression.yml 2>&1) && rc=0 || rc=$?
check "an unsupported expression fails naming it" "[ $rc -ne 0 ] && printf '%s' \"\$out\" | grep -q 'secrets.EXAMPLE'"
check "the real claude-review workflow of this checkout loads" "'$RE' reviewer 'file:$REPO/.github/workflows/claude-review.yml' | jq -e '(.prompt | contains(\"{{PR}}\") and (contains(\"\${{\") | not)) and (.json_schema | type) == \"object\" and (.model | length) > 0' > /dev/null"
check "a snapshot is byte-stable" "[ \"\$(rv workflow-string.yml)\" = \"\$(rv workflow-string.yml)\" ]"
out=$("$RE" reviewer workflow:no-such-ref 2>&1) && rc=0 || rc=$?
check "an unknown git ref exits 2" "[ $rc -eq 2 ]"

norm() { jq -c -L "$REPO/scripts/review-eval/lib" 'include "normalize"; normalize'; }
check "string findings parse path:line and are important only under BLOCK" "[ \"\$(echo '{\"verdict\":\"BLOCK\",\"summary\":\"s\",\"findings\":[\"src/a.sh:12 off by one\",\"\`src/b.sh:3-9\` bad quote\",\"no location here\"]}' | norm | jq -c '[.findings[] | [.path, .start_line, .end_line, .severity, .located]]')\" = '[[\"src/a.sh\",12,12,\"important\",true],[\"src/b.sh\",3,9,\"important\",true],[null,0,0,\"important\",false]]' ]"
check "string findings under PASS are nits and the run is not blocking" "[ \"\$(echo '{\"verdict\":\"PASS\",\"summary\":\"s\",\"findings\":[\"src/a.sh:12 style\"]}' | norm | jq -c '[.findings[0].severity, .blocking]')\" = '[\"nit\",false]' ]"
check "object findings keep their severity, category and location" "[ \"\$(echo '{\"summary\":\"s\",\"findings\":[{\"path\":\"./x.go\",\"start_line\":4,\"end_line\":6,\"category\":\"logic\",\"severity\":\"important\",\"trigger\":\"t\",\"rule_quote\":\"\",\"evidence\":\"e\"},{\"path\":\"\",\"start_line\":0,\"end_line\":0,\"category\":\"proof\",\"severity\":\"important\",\"trigger\":\"no proof\",\"rule_quote\":\"\",\"evidence\":\"\"}]}' | norm | jq -c '[.blocking, (.findings | map([.path, .category, .located]))]')\" = '[true,[[\"x.go\",\"logic\",true],[\"\",\"proof\",false]]]' ]"
check "an output that is not the schema is invalid" "[ \"\$(echo '{\"findings\":\"x\"}' | norm | jq -r .valid)\" = false ]"

exit "$fail"
