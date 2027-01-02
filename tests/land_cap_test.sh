#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND="$REPO/claude/skills/land/land.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME/.claude/verdicts" "$tmp/bin" "$tmp/fake"
vd="$HOME/.claude/verdicts"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
case "$1 $2" in
  "pr view") cat "$FAKE_DIR/view-$3.json"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) echo '{"data":{"repository":{"mergeQueue":null}}}' ;;
  *pulls/*/files*) cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) echo '[]' ;;
  *issues/*/comments*) echo '[]' ;;
  *) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2: $OUT"; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$2" ] && ok "$1" || bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'"; }
run() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'

pr() {
  local n=$1 title=$2 branch=$3 created=$4 names=$5
  jq -n --argjson n "$n" --arg sha "$SHA" --arg t "$title" --arg br "$branch" --arg c "$created" --arg names "$names" --argjson checks "$GREEN" \
    '($names | split(" ")) as $f | {number:$n,url:"https://github.com/o/r/pull/\($n)",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:$br,baseRefName:"main",mergeStateStatus:"CLEAN",labels:[],statusCheckRollup:$checks,changedFiles:($f|length),title:$t,createdAt:$c,files:($f|map({path:.}))}' > "$FAKE_DIR/view-$n.json"
  jq '[.files[] | {filename:.path}]' "$FAKE_DIR/view-$n.json" > "$FAKE_DIR/files-$n.json"
}
current() { cp "$FAKE_DIR/files-$1.json" "$FAKE_DIR/files.json"; }
block() { printf 'findings %s\nReviewed head: %s\nVERDICT: BLOCK\n' "$2" "$SHA" > "$vd/r-$1-$2.md"; }
pass_hist() { printf 'Reviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$vd/r-$1-$2.md"; }
verdict() {
  { for p in "$@"; do echo "Prior: $p"; done; printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$SHA"; } > "$tmp/verdict.md"
}
reset() { rm -f "$FAKE_DIR"/* "$vd"/*; unset LAND_CAP_OVERRIDE; }
three_blocks() { block "$1" aaaaaaa; block "$1" bbbbbbb; block "$1" ccccccc; }
P3=("f1 fixed" "f2 fixed" "f3 open")

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
three_blocks 7
verdict "${P3[@]}"
run check o/r 7 --verdict "$tmp/verdict.md"
code "same PR: cap reached" 1
has "same PR: reason" "REFUSED: review cap reached (3 BLOCKs: "
has "same PR: owner go" "); owner go needed"
has "same PR: names a file" "r-7-aaaaaaa.md"

reset
pr 7 "[feat-5] old" old-branch 2026-12-15T00:00:00Z "x y z"
pr 9 "[feat-5] renamed work" new-branch 2026-12-20T00:00:00Z "a b"
current 9
three_blocks 7
verdict "${P3[@]}"
run check o/r 9 --verdict "$tmp/verdict.md"
code "new PR, same title id: cap carried" 1
has "title id: reason" "review cap reached"

reset
pr 7 "[feat-5] old" work-x 2026-12-15T00:00:00Z "x y z"
pr 9 "[feat-77] fresh id" work-x 2026-12-20T00:00:00Z "a b"
current 9
three_blocks 7
verdict "${P3[@]}"
run check o/r 9 --verdict "$tmp/verdict.md"
code "new PR, same branch: cap carried" 1
has "branch: reason" "review cap reached"

reset
pr 7 "[feat-5] old" feat-5-a 2026-12-15T00:00:00Z "x y z"
pr 9 "[feat-77] fresh id" feat-5-b 2026-12-20T00:00:00Z "a b"
current 9
three_blocks 7
verdict "${P3[@]}"
run check o/r 9 --verdict "$tmp/verdict.md"
code "new PR, same branch id prefix: cap carried" 1

reset
pr 7 "[feat-5] old" old-branch 2026-12-15T00:00:00Z "a b c d"
pr 9 "[feat-77] fresh" new-branch 2026-12-20T00:00:00Z "a b e"
current 9
three_blocks 7
verdict "${P3[@]}"
run check o/r 9 --verdict "$tmp/verdict.md"
code "new PR, file overlap over half: cap carried" 1
has "overlap: reason" "review cap reached"

reset
pr 7 "[feat-5] old" old-branch 2026-12-15T00:00:00Z "a b c d"
pr 9 "[feat-77] fresh" new-branch 2026-12-20T00:00:00Z "a e f"
current 9
three_blocks 7
verdict
run check o/r 9 --verdict "$tmp/verdict.md"
code "overlap of half or less: unrelated" 0
last "overlap of half or less: ready" "READY $SHA"

reset
pr 7 "[feat-5] old" old-branch 2026-11-01T00:00:00Z "a b c d"
pr 9 "[feat-77] fresh" new-branch 2026-12-20T00:00:00Z "a b c"
current 9
three_blocks 7
verdict
run check o/r 9 --verdict "$tmp/verdict.md"
code "overlap but older than 14 days: unrelated" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
three_blocks 7
verdict "${P3[@]}"
LAND_CAP_OVERRIDE=feat-5 run check o/r 7 --verdict "$tmp/verdict.md"
code "override with the change id" 0
last "override: ready" "READY $SHA"
LAND_CAP_OVERRIDE=feat-6 run check o/r 7 --verdict "$tmp/verdict.md"
code "override for another change id" 1
printf 'LAND_CAP_OVERRIDE=feat-5\n' > "$vd/r-7-ddddddd.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "override text in a verdict file does nothing" 1

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
block 7 aaaaaaa
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "later round without Prior lines" 1
has "Prior reason" "Prior: <id> fixed|open|disputed"
verdict "f1 maybe"
run check o/r 7 --verdict "$tmp/verdict.md"
code "malformed Prior line" 1
verdict "f1 fixed"
run check o/r 7 --verdict "$tmp/verdict.md"
code "later round with Prior line" 0
last "later round ready" "READY $SHA"
block 7 bbbbbbb
run check o/r 7 --verdict "$tmp/verdict.md"
code "two earlier BLOCKs, one Prior line" 1
verdict "f1 fixed" "f2 disputed"
run check o/r 7 --verdict "$tmp/verdict.md"
code "two earlier BLOCKs, two Prior lines" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "first round unaffected" 0
last "first round ready" "READY $SHA"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
pass_hist 7 aaaaaaa
pass_hist 7 bbbbbbb
pass_hist 7 ccccccc
pass_hist 7 ddddddd
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "PASS-only history unaffected" 0
last "PASS-only history ready" "READY $SHA"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "a BLOCK verdict is still refused" 1
has "BLOCK reason unchanged" "VERDICT: BLOCK"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
pr 9 "[feat-5] again" feat-5-again 2026-12-21T00:00:00Z "a b c"
pr 11 "[feat-8] other" other-branch 2026-12-21T00:00:00Z "x y z"
current 9
verdict
printf 'no verdict line here\n' > "$vd/r-7-aaaaaaa.md"
run check o/r 9 --verdict "$tmp/verdict.md"
code "malformed verdict of the same change fails closed" 1
has "malformed reason" "cannot parse the verdict in r-7-aaaaaaa.md"
printf 'Reviewed head: %s\nVERDICT: MAYBE\n' "$SHA" > "$vd/r-7-aaaaaaa.md"
run check o/r 9 --verdict "$tmp/verdict.md"
code "unknown verdict word fails closed" 1
rm -f "$vd"/*
printf 'no verdict line here\n' > "$vd/r-11-aaaaaaa.md"
run check o/r 9 --verdict "$tmp/verdict.md"
code "malformed verdict of an unrelated PR is ignored" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
three_blocks 7
run check o/r 7
code "cap applies without --verdict" 1
has "no-verdict reason" "review cap reached"
LAND_CAP_OVERRIDE=feat-5 run check o/r 7
code "no --verdict: override passes the ledger" 3
has "no --verdict: audit line" "ledger: review cap override"
LAND_CAP_OVERRIDE=FEAT-5 run check o/r 7
code "override is case-insensitive" 3

reset
pr 7 "[feat-5] thing" feat-9-thing 2026-12-20T00:00:00Z "a b c"
current 7
three_blocks 7
verdict "${P3[@]}"
LAND_CAP_OVERRIDE=feat-9 run check o/r 7 --verdict "$tmp/verdict.md"
code "override through the branch id" 0
has "override audit line" "ledger: review cap override for feat-9"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
block 7 aaaaaaa
block 7 bbbbbbb
verdict "f1 fixed" "f1 fixed"
run check o/r 7 --verdict "$tmp/verdict.md"
code "repeated Prior id counts once" 1
verdict "f1 fixed" "f2 fixed"
run check o/r 7 --verdict "$tmp/verdict.md"
code "distinct Prior ids pass" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
printf 'Reviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-ABCDEF0.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "BLOCK under a non-conforming name fails closed" 1
has "name reason" "cannot be attributed to a change"
printf 'Reviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$vd/r-7-ABCDEF0.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "PASS under a non-conforming name is ignored" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
printf 'Reviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-x-5-abcdef0.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "BLOCK of a repo whose name extends this one is ignored" 0

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
printf 'Reviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-999-aaaaaaa.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "BLOCK of an unreadable PR stops the check" 2
has "unreadable reason" "cannot compare o/r#999 with o/r#7"

reset
rm -rf "$HOME/.claude/verdicts"
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "missing verdict directory" 0
has "missing directory is stated" "ledger: no verdict directory"
mkdir -p "$vd"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
printf 'first\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-aaaaaaa-agent0001.md"
printf 'second\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-aaaaaaa-agent0002.md"
printf 'third\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-bbbbbbb-delta.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "agent-id and delta names count as three BLOCKs" 1
has "agent-id names are listed" "r-7-aaaaaaa-agent0001.md"
has "delta name is listed" "r-7-bbbbbbb-delta.md"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict "f1 fixed" "f2 fixed"
printf 'same text\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-aaaaaaa.md"
printf 'same text\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-aaaaaaa-agent0001.md"
printf 'same text\nReviewed head: %s\nVERDICT: BLOCK' "$SHA" > "$vd/r-7-aaaaaaa-agent0002.md"
printf 'other text\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-bbbbbbb.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "one report saved under three names counts once" 0
verdict "f1 fixed"
run check o/r 7 --verdict "$tmp/verdict.md"
code "the two distinct BLOCKs need two Prior lines" 1
has "two earlier BLOCKs are named" "the change has 2 earlier BLOCK"

reset
pr 7 "[feat-5] thing" feat-5-thing 2026-12-20T00:00:00Z "a b c"
current 7
verdict
printf 'x\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$vd/r-7-aaaaaaa-bad name.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "a name with a space is still refused" 1
has "refusal lists the three forms" "<repo>-<pr>-<sha7>-<agent-id>.md"

[ "$fail" = 0 ] || exit 1
echo "land cap: all ok"
