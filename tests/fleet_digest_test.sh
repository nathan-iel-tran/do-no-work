#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
# shellcheck disable=SC2034 # vars are read inside check()'s eval strings
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin" "$TMP/data" "$TMP/home"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
repo=""
prev=""
for a in "$@"; do
  [ "$prev" = "-R" ] && repo="$a"
  prev="$a"
done
case "$1 $2" in
  "pr list")
    state=""
    prev=""
    for a in "$@"; do [ "$prev" = "--state" ] && state="$a"; prev="$a"; done
    f="$FAKE_DATA/${repo//\//_}.$state.json"
    [ -f "$f" ] || { echo "gh: not found: $repo" >&2; exit 1; }
    cat "$f" ;;
  "api --paginate")
    path="$3"
    f="$FAKE_DATA/$(printf '%s' "$path" | sed 's#repos/##; s#/issues/#.#; s#/comments##; s#/#_#g').comments.json"
    [ -f "$f" ] || { echo "gh: not found: $path" >&2; exit 1; }
    cat "$f" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
FAKE
stub_install "$TMP/bin" land.sh <<'FAKE'
#!/bin/bash
[ "$1" = check ] || { echo "fake land: unexpected $*" >&2; exit 2; }
echo "$LAND_UNKNOWN_TRIES $2 $3" >> "$FAKE_DATA/land.calls"
f="$FAKE_DATA/land.${2//\//_}.$3"
[ -f "$f.out" ] || { echo "no fixture" >&2; exit 2; }
cat "$f.out"
exit "$(cat "$f.rc")"
FAKE
stub_install "$TMP/bin" date <<'FAKE'
#!/bin/bash
real=$(PATH="$REAL_PATH" command -v date)
args=("$@")
adj=""
fmt=""
for a in "${args[@]}"; do
  case "$a" in
    -u) ;;
    -v-*) adj="${a#-v-}" ;;
    +*) fmt="$a" ;;
    *) echo "date: illegal option -- $a" >&2; exit 1 ;;
  esac
done
case "$adj" in
  [0-9]*[Hdwmy]) ;;
  *) echo "date: -${adj}: Cannot apply date adjustment" >&2; exit 1 ;;
esac
n="${adj%[Hdwmy]}"
case "${adj#"$n"}" in
  H) long=hours ;; d) long=days ;; w) long=weeks ;; m) long=months ;; y) long=years ;;
esac
"$real" -u -d "$n $long ago" "$fmt" 2>/dev/null || "$real" -u "-v-$adj" "$fmt"
FAKE
export REAL_PATH="$PATH"
export PATH="$TMP/bin:$PATH" FAKE_DATA="$TMP/data" HOME="$TMP/home" LAND_SH="$TMP/bin/land.sh"
unset FLEET_FILE
FD="$REPO/bin/fleet-digest"

iso_ago() {
  date -u -v-"$1"H +%Y-%m-%dT%H:%M:%SZ
}
reset() { find "$TMP/data" -type f -delete; }
merged() { echo "[$2]" > "$TMP/data/$1.merged.json"; }
open() { echo "[$2]" > "$TMP/data/$1.open.json"; }
mpr() { printf '{"number":%s,"title":"%s","url":"https://github.com/%s/pull/%s","isDraft":false,"mergedAt":"%s"}' "$1" "$2" "$3" "$1" "$4"; }
opr() { printf '{"number":%s,"title":"%s","url":"https://github.com/%s/pull/%s","isDraft":%s,"mergedAt":null}' "$1" "$2" "$3" "$1" "${4:-false}"; }
land() {
  local repo="$1" n="$2" rc="$3"
  shift 3
  printf '%s\n' "$@" > "$TMP/data/land.${repo//\//_}.$n.out"
  echo "$rc" > "$TMP/data/land.${repo//\//_}.$n.rc"
}
comments() {
  echo "$3" > "$TMP/data/${1//\//_}.$2.comments.json"
}
card() {
  jq -nc --arg t "$1" --arg c "$2" '{id:1,created_at:$c,updated_at:$c,body:("<!-- intent-card -->\nWhat: x\nWhy: y\nRisk: z\nFiles: a/*\nTier: " + $t)}'
}

NOW1=$(iso_ago 1)
OLD=$(iso_ago 72)

echo "-- daily"
reset
merged o_a "$(mpr 7 'fix the thing' o/a "$NOW1"),$(mpr 3 'too old' o/a "$OLD")"
merged o_b ""
open o_a "$(opr 11 'guard pr' o/a),$(opr 12 'hold pr' o/a),$(opr 13 'card pr' o/a),$(opr 14 'ready pr' o/a),$(opr 15 'draft pr' o/a true)"
open o_b ""
land o/a 11 6 'tier: veto (x)' 'HOLD-WAIT https://github.com/o/a/pull/11'
land o/a 12 6 'HOLD-WAIT https://github.com/o/a/pull/12'
land o/a 13 4 'NEEDS-CARD hold https://github.com/o/a/pull/13: no intent card'
land o/a 14 0 'READY abc'
out=$(bash "$FD" daily --repos o/a,o/b)
check "merged line has revert" "grep -qxF 'o/a#7 fix the thing  revert: gh pr revert 7 -R o/a' <<<\"\$out\""
check "merged header" "grep -q '^Merged since ' <<<\"\$out\""
check "old merge excluded" "! grep -q 'too old' <<<\"\$out\""
check "guard path waits on the yes, no clock" "grep -qxF 'o/a#11 guard pr  waiting on your yes' <<<\"\$out\" && ! grep -qi 'veto window\\|left' <<<\"\$out\""
check "hold line" "grep -qxF 'o/a#12 hold pr  waiting on your yes' <<<\"\$out\""
check "card line" "grep -qxF 'o/a#13 card pr  needs hold card: no intent card' <<<\"\$out\""
check "READY pr not listed" "! grep -q 'ready pr' <<<\"\$out\""
check "draft not checked" "! grep -q 'draft pr' <<<\"\$out\" && ! grep -q ' 15\$' \"\$TMP/data/land.calls\""
check "land called with LAND_UNKNOWN_TRIES=1" "grep -q '^1 o/a 11\$' \"\$TMP/data/land.calls\""
check "no Errors section" "! grep -q '^Errors:' <<<\"\$out\""
check "sections in order" "[ \"\$(grep -oE '^(Merged since|Holds:|Cards waiting:)' <<<\"\$out\" | tr '\n' ' ')\" = 'Merged since Holds: Cards waiting: ' ]"

echo "-- --since"
out=$(bash "$FD" daily --repos o/a,o/b --since "$(iso_ago 100)")
check "--since widens window" "grep -qF 'o/a#3 too old  revert: gh pr revert 3 -R o/a' <<<\"\$out\""
check "--since header echoes value" "grep -q '^Merged since $(iso_ago 100 | cut -c1-10)' <<<\"\$out\""
out=$(bash "$FD" daily --repos o/b --since 2999-01-01 2>&1) || true
check "--since date only is normalised" "grep -q 'since 2999-01-01T00:00:00Z' <<<\"\$out\""
rc=0; bash "$FD" daily --repos o/a --since yesterday >/dev/null 2>&1 || rc=$?
check "bad --since exits 2" "[ \$rc -eq 2 ]"

echo "-- land exit 2"
reset
merged o_a ""
open o_a "$(opr 21 'broken pr' o/a),$(opr 22 'guard pr' o/a)"
land o/a 22 6 'HOLD-WAIT https://github.com/o/a/pull/22'
rc=0; out=$(bash "$FD" daily --repos o/a) || rc=$?
check "land error exit stays 0" "[ \$rc -eq 0 ]"
check "land error listed" "grep -q '^Errors:' <<<\"\$out\" && grep -q 'o/a#21 broken pr  land.sh check exit 2' <<<\"\$out\""
check "other PR still reported" "grep -q 'o/a#22 guard pr  waiting on your yes' <<<\"\$out\""

echo "-- no approvers"
reset
merged o_a ""
open o_a "$(opr 31 'owner pr' o/a),$(opr 32 'refused pr' o/a)"
land o/a 31 4 'NEEDS-OWNER veto https://github.com/o/a/pull/31: no approvers'
land o/a 32 1 'REFUSED: policy approver bot is the gh user'
out=$(bash "$FD" daily --repos o/a)
check "needs-owner PR listed under cards" "grep -qxF 'o/a#31 owner pr  needs veto owner approvers: no approvers' <<<\"\$out\""
check "refused policy PR listed as an error" "grep -q 'o/a#32 refused pr  REFUSED: policy approver' <<<\"\$out\""

echo "-- unrecognised land answer"
reset
merged o_a ""
open o_a "$(opr 41 'old answer' o/a),$(opr 42 'ready pr' o/a),$(opr 43 'review pr' o/a),$(opr 44 'red pr' o/a)"
land o/a 41 5 'VETO-WAIT 5h https://github.com/o/a/pull/41'
land o/a 42 0 'READY abc'
land o/a 43 3 'NEEDS-REVIEW abc'
land o/a 44 1 'REFUSED: red: build (failure)'
out=$(bash "$FD" daily --repos o/a)
check "unrecognised land answer listed under Errors" "grep -q '^Errors:' <<<\"\$out\" && grep -q 'o/a#41 old answer  land.sh check exit 5: VETO-WAIT' <<<\"\$out\""
check "ready, review and refused answers stay out of the digest" "! grep -q 'o/a#4[234]' <<<\"\$out\""

echo "-- empty"
reset
merged o_a ""
open o_a ""
out=$(bash "$FD" daily --repos o/a --since 2026-12-01)
check "empty message" "[ \"\$out\" = 'Nothing merged or on hold since 2026-12-01T00:00:00Z.' ]"

echo "-- gh failure"
reset
merged o_a ""
rc=0; out=$(bash "$FD" daily --repos o/a 2>/dev/null) || rc=$?
check "gh list failure exits 2" "[ \$rc -eq 2 ]"
check "gh list failure reported on stdout" "grep -q '^Errors:' <<<\"\$out\" && grep -q 'o/a: gh pr list' <<<\"\$out\""
check "no Nothing line on failure" "! grep -q '^Nothing' <<<\"\$out\""

echo "-- partial gh failure and bad land"
reset
merged o_b "$(mpr 9 'other repo' o/b "$NOW1")"
open o_b "$(opr 31 'lonely' o/b)"
land o/b 31 0 'READY abc'
rc=0; out=$(bash "$FD" daily --repos o/a,o/b 2>/dev/null) || rc=$?
check "other repos still reported after a failing repo" "grep -q '^o/b#9 other repo' <<<\"\$out\" && grep -q '^Errors:' <<<\"\$out\" && [ \$rc -eq 2 ]"
rc=0; out=$(LAND_SH="$TMP/bin/missing.sh" bash "$FD" daily --repos o/b 2>&1) || rc=$?
check "land.sh exit above 6 goes under Errors" "grep -q 'o/b#31 lonely  land.sh check exit 127' <<<\"\$out\""
rc=0; bash "$FD" spotcheck --repos o/a >/dev/null 2>&1 || rc=$?
check "spotcheck gh list failure exits 2" "[ \$rc -eq 2 ]"

echo "-- repo list"
rc=0; bash "$FD" daily >/dev/null 2>&1 || rc=$?
check "no repo list exits 2" "[ \$rc -eq 2 ]"
mkdir -p "$TMP/home/.config/do-no-work"
printf '# c\no/a  # t\n' > "$TMP/home/.config/do-no-work/fleet.txt"
reset
merged o_a "$(mpr 7 'fix' o/a "$NOW1")"
open o_a ""
out=$(bash "$FD" daily)
check "default fleet file read" "grep -q '^o/a#7 fix' <<<\"\$out\""
rc=0; bash "$FD" bogus >/dev/null 2>&1 || rc=$?
check "unknown subcommand exits 2" "[ \$rc -eq 2 ]"

echo "-- spotcheck"
reset
for n in 1 2 3 4 5 6; do
  merged_list="${merged_list:-}${merged_list:+,}$(mpr $n "pr number $n" o/a "$(iso_ago $((n * 10)))")"
  comments o/a $n "[]"
done
merged o_a "$merged_list"
a=$(bash "$FD" spotcheck --repos o/a --seed 42)
b=$(bash "$FD" spotcheck --repos o/a --seed 42)
check "same seed same pick" "[ \"\$a\" = \"\$b\" ]"
check "spot-check line format" "head -n 1 <<<\"\$a\" | grep -qE '^Spot-check: https://github.com/o/a/pull/[0-9]+  pr number [0-9]+  merged [0-9]{4}-[0-9]{2}-[0-9]{2}\$'"
check "spot-check revert line" "tail -n 1 <<<\"\$a\" | grep -qE '^revert: gh pr revert [0-9]+ -R o/a\$'"
seen=""
for s in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  seen="$seen $(bash "$FD" spotcheck --repos o/a --seed "$s" | head -n 1 | sed 's/.*pr number \([0-9]*\).*/\1/')"
done
distinct=$(tr ' ' '\n' <<<"$seen" | grep . | sort -u | wc -l | tr -d ' ')
check "different seeds spread over PRs" "[ \$distinct -ge 3 ]"

echo "-- spotcheck exclusion"
reset
merged o_a "$(mpr 1 'vetoed' o/a "$NOW1"),$(mpr 2 'held' o/a "$NOW1"),$(mpr 3 'auto' o/a "$NOW1"),$(mpr 4 'recarded' o/a "$NOW1"),$(mpr 5 'asked' o/a "$NOW1")"
comments o/a 5 "[$(card ask 2026-12-20T00:00:00Z)]"
comments o/a 1 "[$(card veto 2026-12-20T00:00:00Z)]"
comments o/a 2 "[$(card hold 2026-12-20T00:00:00Z)]"
comments o/a 3 "[$(card auto 2026-12-20T00:00:00Z)]"
comments o/a 4 "[$(card veto 2026-12-20T00:00:00Z),$(card auto 2026-12-21T00:00:00Z)]"
all=""
for s in 1 2 3 4 5 6 7 8 9 10 11 12; do
  all="$all $(bash "$FD" spotcheck --repos o/a --seed "$s" | head -n 1 | sed -E 's/.*  (auto|recarded|asked)  merged.*/\1/')"
done
check "veto and hold PRs never picked" "! grep -qE 'vetoed|held|asked' <<<\"\$all\""
check "newest card decides (veto then auto is eligible)" "grep -q recarded <<<\"\$all\""
check "no-card PR is eligible" "grep -q 'auto' <<<\"\$all\""

echo "-- spotcheck none"
reset
merged o_a "$(mpr 1 'vetoed' o/a "$NOW1")"
comments o/a 1 "[$(card veto 2026-12-20T00:00:00Z)]"
out=$(bash "$FD" spotcheck --repos o/a --days 3)
check "all excluded -> no candidate" "[ \"\$out\" = 'No auto-merged PRs in the last 3 days.' ]"
reset
merged o_a "$(mpr 1 'old' o/a "$OLD")"
out=$(bash "$FD" spotcheck --repos o/a --days 1)
check "outside window -> no candidate" "[ \"\$out\" = 'No auto-merged PRs in the last 1 days.' ]"
rc=0; bash "$FD" spotcheck --repos o/a --days x >/dev/null 2>&1 || rc=$?
check "bad --days exits 2" "[ \$rc -eq 2 ]"
reset
merged o_a "$(mpr 1 'x' o/a "$NOW1")"
rc=0; out=$(bash "$FD" spotcheck --repos o/a 2>/dev/null) || rc=$?
check "card read failure is reported, not picked" "grep -q 'No auto-merged' <<<\"\$out\" && grep -q '^Errors:' <<<\"\$out\" && grep -q 'o/a#1' <<<\"\$out\""

echo "-- spotcheck unparseable comments"
reset
merged o_a "$(mpr 1 'vetoed' o/a "$NOW1")"
echo '<html>oops' > "$TMP/data/o_a.1.comments.json"
out=$(bash "$FD" spotcheck --repos o/a)
check "unparseable comments never picked" "grep -q 'No auto-merged' <<<\"\$out\" && grep -q 'o/a#1' <<<\"\$out\""

rm -rf "$TMP"
exit $fail
