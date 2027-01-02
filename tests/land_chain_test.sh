#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME/.claude/skills" "$tmp/bin" "$tmp/fake" "$tmp/v"
ln -s "$REPO/claude/skills/land" "$HOME/.claude/skills/land"
LAND="$HOME/.claude/skills/land/land.sh"
RP="$REPO/bin/review-pass"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
A=$(printf 'a%.0s' $(seq 1 40))
B=$(printf 'b%.0s' $(seq 1 40))
C=$(printf 'c%.0s' $(seq 1 40))
D=$(printf 'd%.0s' $(seq 1 40))
E=$(printf 'e%.0s' $(seq 1 40))
F=$(printf 'f%.0s' $(seq 1 40))
X=$(printf '1%.0s' $(seq 1 40))
AGENT=agent-0001

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_DIR/calls"
case "$1 $2" in
  "pr view") case "$*" in *" -q "*) jq -r .headRefOid "$FAKE_DIR/view.json" ;; *) cat "$FAKE_DIR/view.json" ;; esac; exit 0 ;;
  "pr comment") cat > "$FAKE_DIR/comment"; echo "WRITE comment" >> "$FAKE_DIR/writes"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) echo '{"data":{"repository":{"mergeQueue":null}}}' ;;
  *pulls/*/files*) cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) echo '[]' ;;
  *issues/*/comments*) echo '[]' ;;
  *statuses/*) echo "WRITE status $*" >> "$FAKE_DIR/writes" ;;
  *compare/*)
    pair=$(sed -E 's#.*compare/([0-9a-f])[0-9a-f]*\.\.\.([0-9a-f])[0-9a-f]*.*#\1-\2#' <<<"$*")
    [ -f "$FAKE_DIR/cmp-$pair.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/cmp-$pair.json" ;;
  *) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2: $OUT"; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$2" ] && ok "$1" || bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'"; }
nowrite() { [ ! -s "$FAKE_DIR/writes" ] && ok "$1" || bad "$1" "wrote: $(cat "$FAKE_DIR/writes")"; }
land() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }
rpass() { rm -f "$FAKE_DIR/writes" "$FAKE_DIR/comment"; RC=0; OUT="$("$RP" "$@" 2>&1)" || RC=$?; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'
setup_pr() {
  rm -f "$FAKE_DIR"/*
  jq -n --arg sha "$1" --argjson checks "$GREEN" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:"feat-5-thing",baseRefName:"main",mergeStateStatus:"CLEAN",labels:[],statusCheckRollup:$checks,changedFiles:2,title:"[feat-5] thing",createdAt:"2026-12-20T00:00:00Z"}' > "$FAKE_DIR/view.json"
  echo '[{"filename":"src/a.sh"},{"filename":"src/b.sh"}]' > "$FAKE_DIR/files.json"
}
cmp_ok() {
  local files=${3:-src/x.sh}
  jq -n --arg s "${4:-ahead}" --arg f "$files" '{status:$s,files:($f | split(" ") | map({filename:.}))}' > "$FAKE_DIR/cmp-${1:0:1}-${2:0:1}.json"
}
full() { printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$2" > "$tmp/v/$1"; }
delta() {
  printf 'Reviewer model: %s\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "${5:-claude-opus-4-8}" "$3" "$2" > "$tmp/v/$1"
  [ "${4:-PASS}" = PASS ] || sed -i.bak "s/VERDICT: PASS/VERDICT: $4/" "$tmp/v/$1"
}
V() { printf '%s/v/%s\n' "$tmp" "$1"; }
chain_file() { { echo "Review chain:"; printf '%s\n' "$@"; } > "$tmp/v/chain.txt"; }
all_links_ok() {
  cmp_ok "$A" "$C"; cmp_ok "$B" "$C"; cmp_ok "$A" "$B"; cmp_ok "$B" "$C"
}

echo "-- valid chains"
setup_pr "$C"
full f.md "$A"; delta d1.md "$B" "$A"; delta d2.md "$C" "$B"
all_links_ok
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "three-link chain" 0
last "three-link chain is READY" "READY $C"
chain_file f.md d1.md d2.md
land check o/r 7 --verdict "$(V chain.txt)"
code "chain file" 0
last "chain file is READY" "READY $C"
land chain o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)"
code "chain subcommand" 0
has "chain ok line" "chain ok: 3 links"
has "chain lists the files" "file: $tmp/v/d2.md"

echo "-- single verdicts unchanged"
full s.md "$C"
land check o/r 7 --verdict "$(V s.md)"
code "single full verdict" 0
last "single full verdict is READY" "READY $C"
delta sd.md "$C" "$B"
land check o/r 7 --verdict "$(V sd.md)"
code "single delta verdict" 1
has "single delta reason unchanged" "not Review scope: full"

echo "-- refusals"
full f.md "$A"; delta d1.md "$B" "$X"; delta d2.md "$C" "$B"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "forged base" 1
has "forged base reason" "delta since $X but link 1 reviewed $A: gap or wrong base"

delta d1.md "$B" "$A"; delta d2.md "$C" "$A"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "gap: base skips a link" 1
has "gap reason" "link 2 reviewed $B: gap or wrong base"

delta d1.md "$B" "$A" BLOCK; delta d2.md "$C" "$B"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "BLOCK in the chain" 1
has "BLOCK reason" "a BLOCK restarts the chain"

delta d1.md "$B" "$A"; delta d2.md "$C" "$B" BLOCK
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "BLOCK as the last link" 1

printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$A" > "$tmp/v/f-block.md"
delta d1.md "$B" "$A"; delta d2.md "$C" "$B"
land check o/r 7 --verdict "$(V f-block.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "chain from a BLOCK" 1
has "chain from a BLOCK reason" "not VERDICT: PASS"

land check o/r 7 --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "chain starting with a delta" 1
has "delta first reason" "starts with a Review scope: full PASS"

full f2.md "$A"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V f2.md)"
code "second link is full" 1
has "second full reason" "link 2 scope"

delta d2.md "$C" "$B" PASS claude-sonnet-4-6
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "Sonnet delta" 1
has "Sonnet reason" "only Opus delta reviews count"
printf 'Review scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$B" "$C" > "$tmp/v/d2.md"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "delta without a model line" 1
has "no model reason" "Reviewer model:"

delta d2.md "$C" "$B"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)"
code "last link is not the PR head" 1
has "last head reason" "last link reviewed $B, the PR head is $C"

delta d2.md "$B" "$B"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "empty delta repeating a head" 1
has "empty delta reason" "not newer"

delta d2.md "$C" "$B"
cmp_ok "$A" "$B" "src/x.sh" diverged
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "delta head not ahead of its base" 1
has "not ahead reason" "is not ahead of"
all_links_ok
cmp_ok "$A" "$C" "src/x.sh" diverged
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "link head not an ancestor of the PR head" 1
has "ancestor reason" "is not an ancestor of the PR head"

all_links_ok
rm -f "$FAKE_DIR/cmp-b-c.json"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "compare fails" 1
has "compare failure reason" "cannot compare"

for p in bin/review-pass claude/skills/land/land.sh claude/hooks/x.sh src/auth/login.go .github/workflows/ci.yml; do
  all_links_ok
  cmp_ok "$B" "$C" "src/ok.sh $p"
  land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
  code "delta touching $p" 1
  has "guard path reason for $p" "touches $p"
done

for p in openspec/specs/pr-checks-gate/spec.md openspec/changes/x/specs/code-guardrails/spec.md openspec/changes/archive/2026-01-01-review-policy/proposal.md; do
  all_links_ok
  cmp_ok "$B" "$C" "src/ok.sh $p"
  land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
  code "delta touching openspec markdown $p" 0
  last "openspec markdown $p does not force a full review" "READY $C"
done
for p in openspec/specs/x/check-guard.py openspec/specs/secrets/spec.md; do
  all_links_ok
  cmp_ok "$B" "$C" "src/ok.sh $p"
  land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
  code "delta touching $p" 1
  has "reason for $p" "touches $p"
done

all_links_ok
many=$(seq 1 300 | sed 's#^#src/f#' | paste -sd' ' -)
cmp_ok "$B" "$C" "$many"
land check o/r 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)"
code "delta with 300 files" 1
has "many files reason" "300 or more files"

setup_pr "$F"
full l1.md "$A"; delta l2.md "$B" "$A"; delta l3.md "$C" "$B"; delta l4.md "$D" "$C"; delta l5.md "$E" "$D"; delta l6.md "$F" "$E"
for p in "$A" "$B" "$C" "$D" "$E"; do cmp_ok "$p" "$F"; done
cmp_ok "$A" "$B"; cmp_ok "$B" "$C"; cmp_ok "$C" "$D"; cmp_ok "$D" "$E"; cmp_ok "$E" "$F"
land check o/r 7 --verdict "$(V l1.md)" --verdict "$(V l2.md)" --verdict "$(V l3.md)" --verdict "$(V l4.md)" --verdict "$(V l5.md)"
code "five links on a six-link history" 1
has "five links, last not the head" "the PR head is $F"
land check o/r 7 --verdict "$(V l2.md)" --verdict "$(V l3.md)" --verdict "$(V l4.md)" --verdict "$(V l5.md)" --verdict "$(V l6.md)"
code "five links ending on the head, starting with a delta" 1
setup_pr "$E"
for p in "$A" "$B" "$C" "$D"; do cmp_ok "$p" "$E"; done
cmp_ok "$A" "$B"; cmp_ok "$B" "$C"; cmp_ok "$C" "$D"; cmp_ok "$D" "$E"
land check o/r 7 --verdict "$(V l1.md)" --verdict "$(V l2.md)" --verdict "$(V l3.md)" --verdict "$(V l4.md)" --verdict "$(V l5.md)"
code "five links ending on the head" 0
setup_pr "$F"
for p in "$A" "$B" "$C" "$D" "$E"; do cmp_ok "$p" "$F"; done
cmp_ok "$A" "$B"; cmp_ok "$B" "$C"; cmp_ok "$C" "$D"; cmp_ok "$D" "$E"; cmp_ok "$E" "$F"
land check o/r 7 --verdict "$(V l1.md)" --verdict "$(V l2.md)" --verdict "$(V l3.md)" --verdict "$(V l4.md)" --verdict "$(V l5.md)" --verdict "$(V l6.md)"
code "six links" 1
has "limit reason" "6 links, over the limit of 5"

setup_pr "$C"
all_links_ok
delta d1.md "$B" "$A"; delta d2.md "$C" "$B"
land chain o/r 7 "$B" "$(V f.md)" "$(V d1.md)"
code "chain on a sha that is not the PR head" 1
has "not the head reason" "is not the head of o/r#7"
land chain o/r 7 short "$(V f.md)" "$(V d1.md)"
code "chain with a short sha" 2
chain_file
land chain o/r 7 "$C" "$(V chain.txt)"
code "empty chain file" 2
has "empty chain file reason" "lists no verdict files"
land chain o/r 7 "$C" "$(V f.md)" "$tmp/v/missing.md"
code "missing link file" 1
has "missing link reason" "cannot read verdict file"
printf 'Review scope: delta since %s\nReviewer model: opus\nVERDICT: PASS\n' "$A" > "$tmp/v/nohead.md"
land chain o/r 7 "$C" "$(V f.md)" "$(V nohead.md)"
code "link without a Reviewed head line" 1
has "no head reason" "no full 'Reviewed head:' line"

echo "-- a BLOCK of the PR newer than the full review"
mkdir -p "$HOME/.claude/verdicts"
printf 'Reviewed head: %s\nVERDICT: BLOCK\n' "$A" > "$HOME/.claude/verdicts/r-7-aaaaaaa.md"
printf 'Prior: f1 fixed\nPrior: f2 fixed\nReview scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$B" > "$tmp/v/fb.md"
delta db.md "$C" "$B"
cmp_ok "$A" "$B"; cmp_ok "$B" "$C"; cmp_ok "$A" "$C"
land check o/r 7 --verdict "$(V fb.md)" --verdict "$(V db.md)"
code "an older BLOCK before the full review" 0
land chain o/r 7 "$C" "$(V fb.md)" "$(V db.md)"
code "chain subcommand accepts an older BLOCK" 0
printf 'Reviewed head: %s\nVERDICT: BLOCK\n' "$D" > "$HOME/.claude/verdicts/r-7-ddddddd.md"
cmp_ok "$D" "$B" "src/x.sh" diverged
land check o/r 7 --verdict "$(V fb.md)" --verdict "$(V db.md)"
code "a BLOCK the chain skips" 1
land chain o/r 7 "$C" "$(V fb.md)" "$(V db.md)"
code "chain subcommand sees the skipped BLOCK" 1
has "skipped BLOCK reason" "a BLOCK restarts the chain"
rm -f "$FAKE_DIR/cmp-d-b.json"
land chain o/r 7 "$C" "$(V fb.md)" "$(V db.md)"
code "BLOCK that cannot be compared" 1
has "BLOCK compare failure reason" "cannot compare the earlier BLOCK"
printf 'Reviewed head: x\nVERDICT: BLOCK\n' > "$HOME/.claude/verdicts/r-7-ddddddd.md"
cmp_ok "$D" "$B" "src/x.sh" diverged
land chain o/r 7 "$C" "$(V fb.md)" "$(V db.md)"
code "BLOCK with no full head falls back to the file name" 1
rm -f "$HOME/.claude/verdicts"/*

echo "-- printed commands, absolute chain paths, usage"
setup_pr "$C"
jq '.labels = [{name:"needs-human"}]' "$FAKE_DIR/view.json" > "$FAKE_DIR/v2.json"
mv "$FAKE_DIR/v2.json" "$FAKE_DIR/view.json"
all_links_ok
full f.md "$A"; delta d1.md "$B" "$A"; delta d2.md "$C" "$B"
land check nathan-iel-tran/do-no-work 7 --verdict "$(V f.md)" --verdict "$(V d1.md)" --verdict "$(V d2.md)" --reviewer "$AGENT"
code "needs-human chain" 0
has "review-pass line holds every file" "run: review-pass nathan-iel-tran/do-no-work 7 $C $(V f.md) $(V d1.md) $(V d2.md) $AGENT"
chain_file f.md d1.md d2.md
land check nathan-iel-tran/do-no-work 7 --verdict "$(V chain.txt)" --reviewer "$AGENT"
has "review-pass line holds the chain file" "run: review-pass nathan-iel-tran/do-no-work 7 $C $(V chain.txt) $AGENT"
chain_file "$(V f.md)" "$(V d1.md)" "$(V d2.md)"
land chain o/r 7 "$C" "$(V chain.txt)"
code "absolute paths in a chain file" 0
land chain o/r 7
code "chain without files" 2

echo "-- review-pass"
setup_pr "$C"
full f.md "$A"; delta d1.md "$B" "$A"; delta d2.md "$C" "$B"
all_links_ok
rpass o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)" "$AGENT"
code "review-pass valid chain" 0
grep -q 'state=success' "$FAKE_DIR/writes" && ok "review-pass posts the status" || bad "review-pass posts the status" "$(cat "$FAKE_DIR/writes" 2>&1)"
grep -q 'delta since' "$FAKE_DIR/comment" && grep -q 'Review scope: full' "$FAKE_DIR/comment" && ok "the comment holds every link" || bad "the comment holds every link" "x"
chain_file f.md d1.md d2.md
rpass o/r 7 "$C" "$(V chain.txt)" "$AGENT"
code "review-pass chain file" 0
grep -q 'delta since' "$FAKE_DIR/comment" && grep -q 'Review scope: full' "$FAKE_DIR/comment" && ok "the chain file's comment holds every link" || bad "the chain file's comment holds every link" "x"
delta d1.md "$B" "$X"
rpass o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)" "$AGENT"
code "review-pass forged base" 1
has "review-pass names the gap" "gap or wrong base"
nowrite "review-pass forged base posts nothing"
delta d1.md "$B" "$A" BLOCK
rpass o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)" "$AGENT"
code "review-pass BLOCK in the chain" 1
nowrite "review-pass BLOCK posts nothing"
delta d1.md "$B" "$A"; delta d2.md "$C" "$B" PASS claude-sonnet-4-6
rpass o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)" "$AGENT"
code "review-pass Sonnet delta" 1
nowrite "review-pass Sonnet delta posts nothing"
delta d2.md "$C" "$B"
rm "$HOME/.claude/skills/land"
rpass o/r 7 "$C" "$(V f.md)" "$(V d1.md)" "$(V d2.md)" "$AGENT"
code "review-pass without land.sh" 2
nowrite "review-pass without land.sh posts nothing"
ln -s "$REPO/claude/skills/land" "$HOME/.claude/skills/land"
full s.md "$C"
rpass o/r 7 "$C" "$(V s.md)" "$AGENT"
code "review-pass single full verdict" 0

[ "$fail" = 0 ] || exit 1
echo "land chain: all ok"
