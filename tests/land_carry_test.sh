#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND_SRC="${LAND_UNDER_TEST:-$REPO/claude/skills/land}"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME/.claude/skills" "$HOME/.claude/verdicts" "$tmp/bin" "$tmp/fake" "$tmp/v"
ln -s "$LAND_SRC" "$HOME/.claude/skills/land"
LAND="$HOME/.claude/skills/land/land.sh"
RP="$REPO/bin/review-pass"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GIT_CONFIG_NOSYSTEM=1
AGENT=agent-0001

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_DIR/calls"
W=$(cat "$FAKE_DIR/work")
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
  *commits/*/statuses*) echo '[]' ;;
  *statuses/*) echo "WRITE status $*" >> "$FAKE_DIR/writes" ;;
  *git/ref/heads/*) [ ! -f "$FAKE_DIR/no-ref" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$FAKE_DIR/base-tip" ;;
  *contents/.github/workflows/*) printf 'name: x\non: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n' ;;
  *compare/*)
    pair=$(sed -E 's#.*compare/([^.]+)\.\.\.([^? ]+).*#\1 \2#' <<<"$*")
    set -- $pair
    r1=$(git -C "$W" rev-parse -q --verify "$1^{commit}") && r2=$(git -C "$W" rev-parse -q --verify "$2^{commit}") || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    set -- "$r1" "$r2"
    if [ "$1" = "$2" ]; then st=identical
    elif git -C "$W" merge-base --is-ancestor "$1" "$2"; then st=ahead
    elif git -C "$W" merge-base --is-ancestor "$2" "$1"; then st=behind
    else st=diverged; fi
    mb=$(git -C "$W" merge-base "$1" "$2" || echo "$1")
    jq -n --arg s "$st" --arg mb "$mb" '{status:$s,merge_base_commit:{sha:$mb},files:[{filename:"x.txt"}]}' ;;
  *) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
lacks() { case "$OUT" in *"$2"*) bad "$1" "unexpected '$2' in: $OUT" ;; *) ok "$1" ;; esac; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2: $OUT"; }
nowrite() { [ ! -s "$FAKE_DIR/writes" ] && ok "$1" || bad "$1" "wrote: $(cat "$FAKE_DIR/writes")"; }
land() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }
rpass() { rm -f "$FAKE_DIR/writes" "$FAKE_DIR/comment"; RC=0; OUT="$("$RP" "$@" 2>&1)" || RC=$?; }

g() { git -C "$W" "$@"; }
put() { printf '%s\n' "$2" > "$W/$1"; }
commit() { put "$1" "$2"; g add -A; g commit -q -m "$3"; }

mkrepo() {
  W=$1
  git init -q -b main "$W"
  put base.txt base
  put c.txt one
  [ "$2" != union ] || put .gitattributes 'c.txt merge=union'
  g add -A; g commit -q -m m1
  M1=$(g rev-parse HEAD)
  g checkout -q -b feat
  commit pr.txt pr f1
  [ "$2" = clean ] || commit c.txt feat-side f2
  A=$(g rev-parse HEAD)
  g checkout -q main
  if [ "$2" = clean ]; then commit main.txt m2 m2; else commit c.txt main-side m2; fi
  M2=$(g rev-parse HEAD)
  commit main2.txt m3 m3
  M3=$(g rev-parse HEAD)
  g checkout -q -B work "$A"
}
reset_work() { g checkout -q -f -B work "$A"; }
merge_in() { g merge -q --no-ff -m "merge $1" "$1"; }
H() { g rev-parse HEAD; }

PR_FILES='[{"filename":"pr.txt"}]'
GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'
setup_pr() {
  rm -rf "$FAKE_DIR"/* "$HOME/.claude/verdicts"/*
  echo "$W" > "$FAKE_DIR/work"
  g update-ref refs/pull/7/head "$1"
  g rev-parse main > "$FAKE_DIR/base-tip"
  jq -n --arg sha "$1" --argjson checks "$GREEN" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:"feat-5-thing",baseRefName:"main",mergeStateStatus:"CLEAN",labels:[],statusCheckRollup:$checks,changedFiles:1,title:"[feat-5] thing",createdAt:"2026-12-20T00:00:00Z"}' > "$FAKE_DIR/view.json"
  printf '%s\n' "${2:-$PR_FILES}" > "$FAKE_DIR/files.json"
  export LAND_GIT_URL="$W"
}
full() { printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$2" > "$tmp/v/$1"; }
V() { printf '%s/v/%s\n' "$tmp" "$1"; }
refused() {
  code "$1" 1
  has "$1: verdict is for another head" "verdict is for another head ($A)"
}

mkrepo "$tmp/clean" clean
CLEAN=$W CA=$A CM1=$M1 CM2=$M2 CM3=$M3
full v.md "$A"

echo "-- clean merges carry the PASS"
reset_work; merge_in "$M2"; H1=$(H)
setup_pr "$H1"
land check o/r 7 --verdict "$(V v.md)"
code "one clean merge" 0
has "one clean merge: READY" "READY $H1"
has "one clean merge: says PASS was for A and carried" "review: verdict PASS was for $A, carried over clean merges of the base branch to $H1"
land chain o/r 7 "$H1" "$(V v.md)"
code "chain subcommand, one clean merge" 0
has "chain says carried" "carried: PASS was for $A, carried over clean merges of the base branch to $H1"
merge_in "$M3"; H2=$(H)
setup_pr "$H2"
land check o/r 7 --verdict "$(V v.md)"
code "two clean merges" 0
has "two clean merges: READY" "READY $H2"
setup_pr "$A"
land check o/r 7 --verdict "$(V v.md)"
has "head equal to A: plain line" "review: verdict PASS on $A"
lacks "head equal to A: no carry note" "carried"

echo "-- review-pass carries and says so"
reset_work; merge_in "$M2"; H1=$(H)
setup_pr "$H1"
rpass o/r 7 "$H1" "$(V v.md)" "$AGENT"
code "review-pass, one clean merge" 0
has "review-pass output names A and H" "PASS was for ${A:0:12}, carried over clean merges"
[ "$(grep -c 'WRITE status' "$FAKE_DIR/writes")" = 1 ] && ok "review-pass posts one status" || bad "review-pass posts one status" "$(cat "$FAKE_DIR/writes")"
grep -q "description=independent reviewer PASS on ${H1:0:12} by $AGENT\$" "$FAKE_DIR/calls" && ok "status description keeps its fixed form" || bad "status description keeps its fixed form" "$(grep statuses "$FAKE_DIR/calls")"
grep -q "PASS was for $A, carried over clean merges of the base branch to $H1" "$FAKE_DIR/comment" && ok "comment says carried" || bad "comment says carried" "$(cat "$FAKE_DIR/comment")"

echo "-- edits hidden in a merge commit"
reset_work; g merge -q --no-ff --no-commit "$M2"; echo sneaky >> "$W/pr.txt"; g add -A; g commit -q -m "merge m2"; HS=$(H)
setup_pr "$HS"
land check o/r 7 --verdict "$(V v.md)"
refused "edit smuggled into the merge"
has "smuggled edit: names the tree" "tree differs"
rpass o/r 7 "$HS" "$(V v.md)" "$AGENT"
code "review-pass refuses the smuggled edit" 1
nowrite "review-pass posts nothing for the smuggled edit"

reset_work; merge_in "$M2"
echo sneaky > "$W/new.txt"; g add -A; g commit -q --amend -m "merge m2"; HN=$(H)
setup_pr "$HN"
land check o/r 7 --verdict "$(V v.md)"
refused "file added to the merge"

echo "-- conflicts"
mkrepo "$tmp/conflict" conflict
full vc.md "$A"
g merge -q --no-ff --no-commit "$M2" 2>/dev/null || true
echo resolved > "$W/c.txt"; g add -A; g commit -q -m "merge m2"; HC=$(H)
setup_pr "$HC"
land check o/r 7 --verdict "$(V vc.md)"
refused "hand-resolved conflict"
has "conflict reason" "conflict"

echo "-- merge of a branch that is not on the base"
W=$CLEAN A=$CA M1=$CM1 M2=$CM2 M3=$CM3
g checkout -q -f -B other "$M1"; commit other.txt o o1; O1=$(g rev-parse HEAD)
reset_work; merge_in "$O1"; HO=$(H)
setup_pr "$HO"
land check o/r 7 --verdict "$(V v.md)"
refused "merge of a non-base branch"
has "non-base reason" "not on the base branch"

echo "-- history other than clean merges"
reset_work; merge_in "$M2"; commit extra.txt x extra; HP=$(H)
setup_pr "$HP"
land check o/r 7 --verdict "$(V v.md)"
refused "plain commit after the merge"
has "plain commit reason" "not a two-parent merge"
reset_work; commit extra.txt x extra; HP=$(H)
setup_pr "$HP"
land check o/r 7 --verdict "$(V v.md)"
refused "plain commit on A"
g checkout -q -f -B rebased "$M3"; commit pr.txt pr f1-rebased; HR=$(H)
setup_pr "$HR"
land check o/r 7 --verdict "$(V v.md)"
refused "rebased branch"
has "rebase reason" "not a two-parent merge"
reset_work
TREE=$(g merge-tree --write-tree "$A" "$M3")
HOCT=$(g commit-tree "$TREE" -p "$A" -p "$M2" -p "$M3" -m octopus)
g update-ref refs/heads/work "$HOCT"
setup_pr "$HOCT"
land check o/r 7 --verdict "$(V v.md)"
refused "octopus merge"
has "octopus reason" "not a two-parent merge"
reset_work; merge_in "$M2"; H1=$(H)
MISSING=$(printf 'c%.0s' $(seq 1 40))
HM=$(printf 'tree %s\nparent %s\nparent %s\nauthor t <t@t> 1 +0000\ncommitter t <t@t> 1 +0000\n\nm\n' "$(g rev-parse "$H1^{tree}")" "$A" "$MISSING" | g hash-object -t commit -w --stdin --literally)
setup_pr "$HM"
land check o/r 7 --verdict "$(V v.md)"
refused "merge with a missing parent object"
has "missing object reason" "cannot fetch"

echo "-- union merge driver"
mkrepo "$tmp/union" union
full vu.md "$A"
g merge -q --no-ff -m "merge m2" "$M2" 2>/dev/null || { echo "union merge did not settle"; fail=1; }
HU=$(H)
setup_pr "$HU"
land check o/r 7 --verdict "$(V vu.md)"
refused "merge=union attribute"
has "union reason" "merge attribute"

echo "-- hostile git environment"
printf '* merge=ours\n' > "$tmp/attrs"
mkrepo "$tmp/hostile" conflict
full vh.md "$A"
g merge -q --no-ff --no-commit -X ours "$M2" 2>/dev/null || true
g add -A; g commit -q -m "merge m2 ours"; HH=$(H)
setup_pr "$HH"
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.attributesFile GIT_CONFIG_VALUE_0="$tmp/attrs" GIT_CONFIG_KEY_1=merge.ours.driver GIT_CONFIG_VALUE_1=true
land check o/r 7 --verdict "$(V vh.md)"
refused "conflict settled by a driver from GIT_CONFIG_COUNT"
has "GIT_CONFIG_COUNT reason" "conflict"
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_KEY_1 GIT_CONFIG_VALUE_1
printf '[core]\n\tattributesFile = %s\n[merge "ours"]\n\tdriver = true\n' "$tmp/attrs" > "$HOME/.gitconfig"
land check o/r 7 --verdict "$(V vh.md)"
refused "conflict settled by a driver from the user's gitconfig"
rm -f "$HOME/.gitconfig"

W=$CLEAN A=$CA M1=$CM1 M2=$CM2 M3=$CM3
echo "-- replace refs and GIT_DIR"
reset_work; g merge -q --no-ff --no-commit "$M2"; echo sneaky >> "$W/pr.txt"; g add -A; g commit -q -m "merge m2"; HS=$(H)
reset_work; merge_in "$M2"; HGOOD=$(H)
setup_pr "$HS"
g replace -f "$HS" "$HGOOD"
RC=0; OUT="$(cd "$W" && GIT_DIR="$W/.git" bash "$LAND" check o/r 7 --verdict "$(V v.md)" 2>&1)" || RC=$?
refused "replace ref and GIT_DIR do not steer the check"
g replace -d "$HS"

echo "-- the base as GitHub has it"
reset_work; g checkout -q -f -B lying "$M3"; g merge -q --no-ff -m "take other" "$O1"; LIE=$(g rev-parse HEAD)
reset_work; merge_in "$O1"; HO=$(H)
setup_pr "$HO"
g update-ref refs/heads/main "$LIE"
echo "$M3" > "$FAKE_DIR/base-tip"
land check o/r 7 --verdict "$(V v.md)"
refused "remote serving a different base tip than the API"
has "different base tip reason" "not the tip GitHub reports"
g update-ref refs/heads/main "$M3"

echo "-- failed reads"
reset_work; merge_in "$M2"; H1=$(H)
setup_pr "$H1"
LAND_GIT_URL="$tmp/nowhere" land check o/r 7 --verdict "$(V v.md)"
refused "failed fetch"
has "failed fetch: reason" "cannot fetch"
touch "$FAKE_DIR/no-ref"
land check o/r 7 --verdict "$(V v.md)"
refused "base tip unreadable"
has "base tip unreadable reason" "cannot read the tip"
rm -f "$FAKE_DIR/no-ref"
cat > "$tmp/bin/git" <<'GIT'
#!/bin/bash
[ "$1" != version ] || { echo "git version 2.30.0"; exit 0; }
GIT_REAL=$(PATH=${PATH#*:} command -v git)
exec "$GIT_REAL" "$@"
GIT
chmod +x "$tmp/bin/git"
land check o/r 7 --verdict "$(V v.md)"
refused "git older than 2.38"
has "old git reason" "older than 2.38"
rm -f "$tmp/bin/git"

echo "-- tiers"
setup_pr "$H1" '[{"filename":"install.sh"}]'
land chain o/r 7 "$H1" "$(V v.md)"
code "veto PR" 1
has "veto PR: another head" "verdict is for another head ($A)"
has "veto PR: reason" "tier veto"
setup_pr "$H1" '[{"filename":"deploy/prod.env"}]'
land chain o/r 7 "$H1" "$(V v.md)"
has "hold PR: another head" "verdict is for another head ($A)"
setup_pr "$H1" '[{"filename":".github/actions/x/run.sh","status":"modified"}]'
land chain o/r 7 "$H1" "$(V v.md)"
code "workflow PR" 1
has "workflow PR: another head" "verdict is for another head ($A)"
has "workflow PR: reason" "workflow or local action"

echo "-- a later BLOCK cancels the carry"
setup_pr "$H1"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$H1" > "$HOME/.claude/verdicts/r-7-${H1:0:7}.md"
land chain o/r 7 "$H1" "$(V v.md)"
code "BLOCK on H" 1
has "BLOCK on H reason" "verdict is for another head ($A)"
rm -f "$HOME/.claude/verdicts"/*
reset_work; merge_in "$M2"; merge_in "$M3"; H2=$(H)
setup_pr "$H2"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$H1" > "$HOME/.claude/verdicts/r-7-${H1:0:7}.md"
land chain o/r 7 "$H2" "$(V v.md)"
code "BLOCK between A and H" 1
has "BLOCK between reason" "verdict is for another head ($A)"

echo "-- a delta verdict is never carried"
setup_pr "$H1"
printf 'Review scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$M1" "$A" > "$tmp/v/delta.md"
land check o/r 7 --verdict "$(V delta.md)"
code "delta verdict" 1
has "delta verdict reason" "not Review scope: full"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$A" > "$tmp/v/block.md"
land check o/r 7 --verdict "$(V block.md)"
has "BLOCK verdict reason" "not VERDICT: PASS"
rpass o/r 7 "$H1" "$(V delta.md)" "$AGENT"
code "review-pass refuses a delta verdict" 1
nowrite "review-pass posts nothing for a delta verdict"

echo "-- limits"
W=$CLEAN A=$CA
reset_work; merge_in "$M2"; merge_in "$M3"
g checkout -q -f main
for i in 4 5 6 7 8; do commit "main$i.txt" "m$i" "m$i"; eval "M$i=\$(g rev-parse HEAD)"; done
reset_work
for c in "$M2" "$M3" "$M4" "$M5" "$M6"; do merge_in "$c"; done
H5=$(H)
setup_pr "$H5"
land check o/r 7 --verdict "$(V v.md)"
code "five merges" 0
merge_in "$M7"; H6=$(H)
setup_pr "$H6"
land check o/r 7 --verdict "$(V v.md)"
refused "six merges"
has "six merges reason" "more than 5 merges"
setup_pr "$H5"
jq '.baseRefName="a..b"' "$FAKE_DIR/view.json" > "$FAKE_DIR/v2" && mv "$FAKE_DIR/v2" "$FAKE_DIR/view.json"
land chain o/r 7 "$H5" "$(V v.md)"
has "unusable base branch name" "unusable base branch name"
setup_pr "$H5"
cat > "$tmp/bin/git" <<'GIT'
#!/bin/bash
[ "$1" != version ] || { echo "git version 3.0.0"; exit 0; }
GIT_REAL=$(PATH=${PATH#*:} command -v git)
exec "$GIT_REAL" "$@"
GIT
chmod +x "$tmp/bin/git"
land check o/r 7 --verdict "$(V v.md)"
code "git 3.0 is new enough" 0
rm -f "$tmp/bin/git"

echo "-- unreadable files and a broken land.sh"
setup_pr "$H5"
rm -f "$FAKE_DIR/files.json"
land chain o/r 7 "$H5" "$(V v.md)"
has "unreadable PR files" "cannot classify the files"
setup_pr "$H5"
mv "$HOME/.claude/skills/land" "$HOME/.claude/skills/land.real"
rpass o/r 7 "$H5" "$(V v.md)" "$AGENT"
code "review-pass without land.sh" 1
nowrite "review-pass without land.sh posts nothing"
mkdir "$tmp/fakeland"
printf '#!/bin/bash\necho "chain ok: 1 links"\n' > "$tmp/fakeland/land.sh"
ln -s "$tmp/fakeland" "$HOME/.claude/skills/land"
rpass o/r 7 "$H5" "$(V v.md)" "$AGENT"
code "review-pass when land.sh confirms no carry" 1
has "no carry confirmation reason" "did not confirm a carry"
nowrite "review-pass posts nothing without a carry confirmation"
rm -f "$HOME/.claude/skills/land"
mv "$HOME/.claude/skills/land.real" "$HOME/.claude/skills/land"

exit "$fail"
