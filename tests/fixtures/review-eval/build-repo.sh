#!/bin/bash
set -euo pipefail

OUT="${1:?usage: build-repo.sh <out-dir>}"
SRC="$OUT/src"
CLONE="$OUT/clone"
BASE=1767225600
SLUG="example/widget"
SPEC="$OUT/prs.tsv"

iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2> /dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }
at() { echo $((BASE + $1 * 86400)); }
g() { git -C "$SRC" -c user.name=dev -c user.email=dev@example.com "$@"; }
commit() {
  GIT_AUTHOR_DATE="@$2 +0000" GIT_COMMITTER_DATE="@$2 +0000" g commit -q -m "$1"
}
put() {
  local f="$SRC/$1"
  mkdir -p "$(dirname "$f")"
  cat > "$f"
}
lines() { local i; for i in $(seq "$1" "$2"); do printf 'line_%s=%s\n' "$i" "$i"; done; }
sha() { g rev-parse "$1"; }

mkdir -p "$OUT"
git init -q -b main "$SRC"
: > "$SPEC"
echo "SLUG=$SLUG" > "$OUT/shas.env"

put src/calc.sh <<'F'
#!/bin/bash
set -eu
sum() {
  local total=0
  for n in "$@"; do
    total=$((total + n))
  done
  echo "$total"
}
F
put src/drift.sh <<'F'
#!/bin/bash
set -eu
limit=10
name=widget
mode=fast
path=/tmp
echo "ready"
exit 0
F
put README.md <<'F'
widget
a small widget
F
g add -A
commit "initial import" "$(at 0)"

pr_begin() {
  g checkout -q -b "pr-$1" main
}
pr_commit() {
  g add -A
  commit "work on #$1 ($2)" "$(at "$3")"
}
pr_end() {
  local n=$1 title=$2 day=$3 body=${4:-} author=${5:-dev} bot=${6:-false} msg=${7:-} head m
  head=$(sha "pr-$n")
  g checkout -q main
  g merge -q --squash "pr-$n" > /dev/null 2>&1
  commit "${msg:-$title (#$n)}" "$(at "$day")"
  m=$(sha main)
  g update-ref "refs/pull/$n/head" "$head"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$title" "$(iso "$(at "$day")")" "$m" "$head" "$author" "$bot" "$(printf '%s' "$body" | base64 | tr -d '\n')" >> "$SPEC"
  printf 'M%s=%s\nH%s=%s\n' "$n" "$m" "$n" "$head" >> "$OUT/shas.env"
}
revert_pr() {
  local n=$1 target_sha=$2 title=$3 day=$4 body=$5 msg=$6 head m
  pr_begin "$n"
  g revert -n "$target_sha" > /dev/null
  pr_commit "$n" revert "$((day - 1))"
  pr_end "$n" "$title" "$day" "$body" dev false "$msg"
}

pr_begin 1
cat >> "$SRC/src/calc.sh" <<'F'
average() {
  local count=$#
  local total
F
pr_commit 1 "average head" 9
cat >> "$SRC/src/calc.sh" <<'F'
  total=$(sum "$@")
  echo $((total / (count - 1)))
}
F
pr_commit 1 "average body" 10
pr_end 1 "feat: add average helper" 10

pr_begin 2
put src/feature.sh <<'F'
#!/bin/bash
set -eu
feature_enabled() {
  [ -n "${FEATURE:-}" ]
}
feature_run() {
  if feature_enabled; then
    echo "feature on"
  fi
}
feature_run
F
pr_commit 2 feature 11
pr_end 2 "feat: add feature" 12
M2=$(sha main)

revert_pr 4 "$M2" 'Revert "feat: add feature (#2)"' 14 $'Reverts example/widget#2\n\nBreaks the nightly job when FEATURE is unset' $'Revert "feat: add feature (#2)" (#4)\n\nThis reverts commit '"$M2"'.'

pr_begin 3
sed -i.bak 's|echo $((total / (count - 1)))|echo $((total / count))|' "$SRC/src/calc.sh" && rm -f "$SRC/src/calc.sh.bak"
pr_commit 3 fix 14
pr_end 3 "[NO-TICKET] fix: average divides by count" 15

pr_begin 5
put src/other.sh <<'F'
#!/bin/bash
set -eu
other() {
  local a=$1
  local b=$2
  echo "$((a + b))"
}
other "$@"
F
pr_commit 5 other 15
pr_end 5 "feat: add other" 16
M5=$(sha main)
revert_pr 6 "$M5" '[NO-TICKET] chore: undo add other' 17 "" $'Revert "add other" (#6)\n\nThis reverts commit '"$M5"'.'

pr_begin 7
put src/third.sh <<'F'
#!/bin/bash
set -eu
third() {
  local x=$1
  echo "$((x * 3))"
}
third "$@"
F
pr_commit 7 third 17
pr_end 7 "feat: third" 18
M7=$(sha main)
revert_pr 8 "$M7" 'Revert "feat: third (#7)"' 19 "" 'Revert "feat: third (#7)" (#8)'

pr_begin 9
sed -i.bak 's|^mode=fast$|mode=${RETRY:+slow}|' "$SRC/src/drift.sh" && rm -f "$SRC/src/drift.sh.bak"
pr_commit 9 slow 20
g checkout -q main
X9=$(sha main)
echo "X9=$X9" >> "$OUT/shas.env"

pr_begin 10
sed -i.bak '1a\
defaults() {\
  limit=5\
  name=default\
}' "$SRC/src/drift.sh" && rm -f "$SRC/src/drift.sh.bak"
pr_commit 10 defaults 20
pr_end 10 "chore: add defaults" 21
pr_end 9 "feat: slow mode on retries" 22

pr_begin 11
sed -i.bak 's|^mode=${RETRY:+slow}$|mode=${RETRY:-fast}|' "$SRC/src/drift.sh" && rm -f "$SRC/src/drift.sh.bak"
pr_commit 11 fix 23
pr_end 11 "fix: slow mode default" 24

pr_begin 12
printf 'a small widget, now documented\n' >> "$SRC/README.md"
pr_commit 12 typo 24
pr_end 12 "fix: typo in readme" 25

pr_begin 13
put src/guard.sh <<'F'
#!/bin/bash
set -eu
check() {
  local value=$1
  echo "${value}" | tr a-z A-Z
}
F
pr_commit 13 guard 25
pr_end 13 "feat: add guard" 26

pr_begin 14
sed -i.bak '/^  local value=\$1$/a\
  [ -n "$value" ] || return 1' "$SRC/src/guard.sh" && rm -f "$SRC/src/guard.sh.bak"
pr_commit 14 fix 27
pr_end 14 "fix: handle empty value in check" 28

pr_begin 15
{ printf '#!/bin/bash\nset -eu\n'; lines 1 10; } | put src/old.sh
pr_commit 15 old 29
pr_end 15 "feat: add old script" 30

pr_begin 17
{ printf '#!/bin/bash\nset -eu\n'; lines 1 8; } | put src/share.sh
pr_commit 17 share 30
pr_end 17 "feat: add share script" 31

pr_begin 18
{ printf '#!/bin/bash\nset -eu\n'; lines 1 2; } | put src/share2.sh
pr_commit 18 share2 31
pr_end 18 "feat: add second share script" 32

pr_begin 19
sed -i.bak -e '3,10s/=\([0-9]*\)$/=\1x/' "$SRC/src/share.sh" && rm -f "$SRC/src/share.sh.bak"
sed -i.bak -e '3,4s/=\([0-9]*\)$/=\1y/' "$SRC/src/share2.sh" && rm -f "$SRC/src/share2.sh.bak"
mkdir -p "$SRC/changelog.d"
echo "Tighten the share script values so empty lines are rejected." > "$SRC/changelog.d/fix-5.md"
pr_commit 19 share-fix 33
pr_end 19 "chore: tighten share checks" 34

pr_begin 20
{ printf '#!/bin/bash\nset -eu\n'; lines 1 28; } | put src/clean.sh
pr_commit 20 clean 34
pr_end 20 "feat: add clean script" 35

pr_begin 21
{ printf '#!/bin/bash\nset -eu\n'; lines 1 18; } | put src/bot.sh
pr_commit 21 bot 35
pr_end 21 "chore(deps): bump thing" 36 "" "dependabot[bot]" true

pr_begin 22
{ printf '#!/bin/bash\n'; lines 1 2; } | put src/tiny.sh
pr_commit 22 tiny 36
pr_end 22 "chore: tiny" 37

pr_begin 24
{ printf '#!/bin/bash\nset -eu\n'; lines 1 13; } | put src/clean2.sh
pr_commit 24 clean2 37
pr_end 24 "feat: add second clean script" 38

pr_begin 16
sed -i.bak -e '5,6s/=\([0-9]*\)$/=\1z/' "$SRC/src/old.sh" && rm -f "$SRC/src/old.sh.bak"
pr_commit 16 old-fix 149
pr_end 16 "fix: old script values" 150

pr_begin 23
{ printf '#!/bin/bash\nset -eu\n'; lines 1 20; } | put src/recent.sh
pr_commit 23 recent 329
pr_end 23 "feat: add recent script" 330

git clone -q --no-local --single-branch --branch main --no-tags "$SRC" "$CLONE"

jq -R -s -c --arg slug "$SLUG" '
  split("\n") | map(select(length > 0) | split("\t"))
  | map({number: (.[0] | tonumber), title: .[1], mergedAt: .[2], mergeCommit: {oid: .[3]}, headRefOid: .[4],
         author: {login: .[5], is_bot: (.[6] == "true")}, body: (.[7] | @base64d), baseRefName: "main",
         additions: 0, deletions: 0, url: "https://github.com/\($slug)/pull/\(.[0])"})' "$SPEC" > "$OUT/prs.json"
echo "NOW=$((BASE + 334 * 86400))" >> "$OUT/shas.env"
