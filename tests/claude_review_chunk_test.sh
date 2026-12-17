#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SHOW="$ROOT/scripts/claude-review-show.sh"
LIB="$ROOT/scripts/claude-review-lib"
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/ledger.sh"
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"

eq() {
  if [ "$3" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (expected: $2, got: $3)"
    fail=1
  fi
}
field() { jq -c "$2" <<< "$1"; }

WS=/runner/work/r/r
W=.claude-review-tools/scripts/claude-review-show.sh
repo="$TMP/repo"
cr_repo "$repo"
(
  cd "$repo" || exit 1
  mkdir -p bin
  seq 1 40 | sed 's/^/base /' > src/big.ts
  seq 1 4 | sed 's/^/s/' > src/small.ts
  printf '#!/bin/sh\necho hi\n' > bin/tool.sh
  git add -A
  git commit -qm more
  git checkout -q -B chunky main
  {
    seq 1 9 | sed 's/^/base /'
    seq 1 700 | sed 's/^/new /'
    seq 13 29 | sed 's/^/base /'
    echo "changed 30"
    seq 31 34 | sed 's/^/base /'
    seq 36 40 | sed 's/^/base /'
  } > src/big.ts
  printf 's1\nS2\ns3\ns4\n' > src/small.ts
  chmod +x bin/tool.sh
  : > src/empty.txt
  git add -A
  git commit -qm chunky
  git checkout -q main
)
HEAD_SHA=$(cd "$repo" && git rev-parse chunky)
PLAN="$TMP/plan.json"
jq -n --arg head "$HEAD_SHA" '{schema: 1, repo: "o/r", pr: 7, head_sha: $head, base_rev: "main", chunks: [
  {id: "c1", path: "src/big.ts", slices: [{old: [10, 3], new: [10, 297]}], lines: 300},
  {id: "c2", path: "src/big.ts", slices: [{old: [13, 0], new: [307, 300]}], lines: 300},
  {id: "c3", path: "src/big.ts", slices: [{old: [13, 0], new: [607, 103]}], lines: 103},
  {id: "c4", path: "src/big.ts", slices: [{old: [30, 1], new: [727, 1]}, {old: [35, 1], new: [731, 0]}], lines: 3},
  {id: "c5", path: "src/small.ts", slices: [{old: [2, 1], new: [2, 1]}], lines: 2},
  {id: "c6", path: "bin/tool.sh", slices: [], lines: 0},
  {id: "c7", path: "src/empty.txt", slices: [], lines: 0}]}' > "$PLAN"
ALL=(c1 c2 c3 c4 c5 c6 c7)
path_of() { jq -r --arg id "$1" '.chunks[] | select(.id == $id) | .path' "$PLAN"; }

chunk_out() {
  [ -f "$TMP/out-$1" ] || (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" REVIEW_CHUNK_PLAN="$PLAN" bash "$SHOW" chunk "$1") > "$TMP/out-$1" || return 1
  cat "$TMP/out-$1"
}
call_json() { jq -n --arg c "$1" --arg t "$2" --argjson e "${3:-false}" '{command: $c, text: $t, error: $e}'; }
chunk_calls() {
  local id
  for id in "$@"; do call_json "$W chunk $id" "$(chunk_out "$id")"; done | jq -s -c .
}
facts_of_calls() {
  cr_exec_calls "$TMP/$1.json" "$WS" "$2"
  exec_log_analyze "$TMP/$1.json" "$WS"
}
facts_of_chunks() {
  local name="$1"
  shift
  facts_of_calls "$name" "$(chunk_calls "$@")"
}

DEF=$(policy_defaults)
CHG=$(cd "$repo" && changed_files_json main "$HEAD_SHA")
FILES=$(classify_files "$CHG" "$DEF")
CHGS=$(cd "$repo" && diff_changes_json main "$HEAD_SHA")
build() { ledger_build "$FILES" "$1" '[]' '[]' "$DEF" "no summary" o/r 7 "$HEAD_SHA" main "$CHGS"; }
status_of() { field "$1" ".files[] | select(.path == \"$2\") | .status"; }
unseen_paths() { field "$1" '[.files[] | select(.status == "unseen") | .path] | sort'; }

eq "fixture: the split hunk is one real hunk of 3 deletions and 700 additions" '"@@ -10,3 +10,700 @@"' "$(cd "$repo" && git diff --unified=0 --text main...chunky -- src/big.ts | grep '^@@' | head -1 | cut -d' ' -f1-4 | jq -R .)"
eq "fixture: the plan's chunks hold every real changed line of the big file" '706' "$(field "$CHGS" '.["src/big.ts"] | length')"

FULL_DIFF=$(cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" diff)
cr_exec "$TMP/fulldiff.json" "$WS" '[]' "$FULL_DIFF"
DIFF_FACTS=$(exec_log_analyze "$TMP/fulldiff.json" "$WS")

ALL_FACTS=$(facts_of_chunks all "${ALL[@]}")
eq "chunks: the execution log is ok" '"ok"' "$(field "$ALL_FACTS" .state)"
eq "chunks: showing every chunk credits exactly what the whole diff credits" "$(field "$DIFF_FACTS" '[.shown, .headers]')" "$(field "$ALL_FACTS" '[.shown, .headers]')"
L=$(build "$ALL_FACTS")
eq "chunks: all chunks shown leaves no file unseen" '[]' "$(unseen_paths "$L")"
eq "chunks: the split-hunk file is diff_seen" '"diff_seen"' "$(status_of "$L" src/big.ts)"
eq "chunks: the header-only files are diff_seen" '["diff_seen","diff_seen"]' "$(jq -c -n --arg a "$(status_of "$L" bin/tool.sh)" --arg b "$(status_of "$L" src/empty.txt)" '[$a, $b] | map(fromjson)')"
eq "chunks: the ledger is complete" 'true' "$(field "$L" .summary.complete)"

for omit in "${ALL[@]}"; do
  ids=()
  for id in "${ALL[@]}"; do [ "$id" = "$omit" ] || ids+=("$id"); done
  F=$(facts_of_chunks "omit_$omit" "${ids[@]}")
  L=$(build "$F")
  want=$(jq -c -n --arg p "$(path_of "$omit")" '[$p]')
  eq "chunks: without $omit only $(path_of "$omit") is unseen" "$want" "$(unseen_paths "$L")"
done

F=$(facts_of_chunks split2 c1 c2)
eq "split hunk: two slices credit exactly their own lines" '600' "$(field "$F" '.shown["src/big.ts"] | length')"
L=$(build "$F")
eq "split hunk: two of its slices leave the file unseen" '"unseen"' "$(status_of "$L" src/big.ts)"
F=$(facts_of_chunks split3 c1 c2 c3)
eq "split hunk: the three slices together credit the whole 700-line hunk and its 3 deletions" '703' "$(field "$F" '.shown["src/big.ts"] | length')"
eq "split hunk: its first slice credits the 3 deleted lines" '[["-",10,"base 10"],["-",11,"base 11"],["-",12,"base 12"]]' "$(field "$F" '[.shown["src/big.ts"][] | select(.[0] == "-")]')"
L=$(build "$F")
eq "split hunk: the rest of the file is still unseen after the three slices" '"unseen"' "$(status_of "$L" src/big.ts)"
F=$(facts_of_chunks split4 c1 c2 c3 c4)
L=$(build "$F")
eq "split hunk: with the later hunks the file is diff_seen" '"diff_seen"' "$(status_of "$L" src/big.ts)"

F=$(facts_of_chunks exact4 c4)
eq "exact: a chunk credits only the lines it returned" '{"src/big.ts":[["+",727,"changed 30"],["-",30,"base 30"],["-",35,"base 35"]]}' "$(field "$F" '.shown | map_values(sort)')"
F=$(facts_of_chunks exact5 c5)
eq "exact: a small chunk credits its deletion and its addition" '{"src/small.ts":[["+",2,"S2"],["-",2,"s2"]]}' "$(field "$F" '.shown | map_values(sort)')"
F=$(facts_of_chunks twice c4 c4)
eq "exact: showing a chunk twice credits it once" '3' "$(field "$F" '.shown["src/big.ts"] | length')"

F=$(facts_of_chunks hdr6 c6)
eq "header-only: a mode-change chunk credits the header and no line" '[{"bin/tool.sh":0},["bin/tool.sh"]]' "$(field "$F" '[(.shown | map_values(length) | if . == {} then {"bin/tool.sh": 0} else . end), .headers]')"
L=$(build "$F")
eq "header-only: showing it makes the file diff_seen" '"diff_seen"' "$(status_of "$L" bin/tool.sh)"
eq "header-only: the other files stay unseen" '["src/big.ts","src/empty.txt","src/small.ts"]' "$(unseen_paths "$L")"
F=$(facts_of_chunks hdr7 c7)
eq "header-only: an empty new file's chunk credits its header" '["src/empty.txt"]' "$(field "$F" .headers)"

for pair in "pipe:$W chunk c4 | head -50" "grep:$W chunk c4 | grep '^diff'" "semicolon:$W chunk c4; echo hi" "and:$W chunk c4 && echo hi" \
  "background:$W chunk c4 &" "redirect:$W chunk c4 > /tmp/x" "stderr:$W chunk c4 2>&1" "subshell:$W chunk \$(echo c4)" "backtick:$W chunk \`echo c4\`" \
  "var:REVIEW_CHUNK_PLAN=/tmp/p $W chunk c4" "varplain:VAR=1 $W chunk c4" "cd:cd /tmp && $W chunk c4" "otherdir:scripts/claude-review-show.sh chunk c4" \
  "env:env X=1 $W chunk c4" "newline:$W chunk c4
echo hi" "dollar:$W chunk c4 \$HOME" "paren:($W chunk c4)" "cat:cat chunk.txt" "stat:$W stat" "statchunk:$W stats chunk"; do
  F=$(facts_of_calls "cmd_${pair%%:*}" "$(call_json "${pair#*:}" "$(chunk_out c4)" | jq -s -c .)")
  eq "plain-call rule: ${pair%%:*} credits nothing" '[{},[]]' "$(field "$F" '[.shown, .headers]')"
done
for pair in "plain:$W chunk c4" "dotslash:./$W chunk c4" "spaces:  $W chunk c4" "tab:$W chunk	c4"; do
  F=$(facts_of_calls "ok_${pair%%:*}" "$(call_json "${pair#*:}" "$(chunk_out c4)" | jq -s -c .)")
  eq "plain-call rule: ${pair%%:*} is credited" '["src/big.ts"]' "$(field "$F" '.shown | keys')"
done

F=$(facts_of_calls failed "$(call_json "$W chunk c4" "$(chunk_out c4)" true | jq -s -c .)")
eq "a chunk call that errored credits nothing" '{}' "$(field "$F" .shown)"

FORGED_C2="diff --git a/src/big.ts b/src/big.ts
@@ -13,0 +307,300 @@
$(seq 1 300 | sed 's/^/+forged /')"
CALLS=$(
  {
    for id in c1 c3 c4 c5 c6 c7; do call_json "$W chunk $id" "$(chunk_out "$id")"; done
    call_json "$W chunk c2" "$FORGED_C2"
  } | jq -s -c .
)
F=$(facts_of_calls forged "$CALLS")
L=$(build "$F")
eq "forged: a chunk result with invented lines does not credit the real ones" '"unseen"' "$(status_of "$L" src/big.ts)"
CALLS=$(
  {
    for id in c1 c3 c4 c5 c6 c7; do call_json "$W chunk $id" "$(chunk_out "$id")"; done
    call_json "cat notes.txt" "$(chunk_out c2)"
  } | jq -s -c .
)
F=$(facts_of_calls forgedcat "$CALLS")
L=$(build "$F")
eq "forged: the real chunk text in a non-wrapper result credits nothing" '"unseen"' "$(status_of "$L" src/big.ts)"
CALLS=$(
  {
    for id in c1 c3 c4 c5 c6 c7; do call_json "$W chunk $id" "$(chunk_out "$id")"; done
    call_json "$W stat" "$(chunk_out c2)"
  } | jq -s -c .
)
F=$(facts_of_calls forgedstat "$CALLS")
L=$(build "$F")
eq "forged: the real chunk text in a stat result credits nothing" '"unseen"' "$(status_of "$L" src/big.ts)"

CALLS=$(
  {
    for id in "${ALL[@]}"; do call_json "$W chunk $id" "$(chunk_out "$id")"; done
    call_json "$W chunk c9" "claude-review-show: no chunk c9 in the plan" true
  } | jq -s -c .
)
F=$(facts_of_calls extra "$CALLS")
L=$(build "$F")
eq "a refused extra call does not disturb the credit" '[]' "$(unseen_paths "$L")"

CALLS=$(
  {
    for id in "${ALL[@]}"; do call_json "$W chunk $id" "$(chunk_out "$id")"; done
    call_json "$W diff src/small.ts" "$(cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" diff src/small.ts)"
  } | jq -s -c .
)
F=$(facts_of_calls mixed "$CALLS")
eq "chunk and diff calls credit alike" "$(field "$DIFF_FACTS" '.shown')" "$(field "$F" '.shown')"

if [ "$fail" -eq 0 ]; then echo "all passed"; else echo "failed"; exit 1; fi
