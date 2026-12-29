#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFY="$REPO/bin/dnw-verify"
. "$REPO/tests/exec_cache_lib.sh"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

eq() { [ "$1" = "$2" ]; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
lacks() { ! has "$1" "$2"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME" "$TMP/fakebin"
export GIT_CONFIG_GLOBAL="$HOME/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset DNW_VERIFY_TIMEOUT

stub_install "$TMP/fakebin" cp <<'FAKE'
#!/bin/bash
[ ! -f "$CTL/fail-cp" ] || { echo "cp: injected failure" >&2; exit 1; }
exec /bin/cp "$@"
FAKE
stub_install "$TMP/fakebin" mv <<'FAKE'
#!/bin/bash
[ ! -f "$CTL/fail-mv" ] || { echo "mv: injected failure" >&2; exit 1; }
exec /bin/mv "$@"
FAKE
stub_install "$TMP/fakebin" sleep <<'FAKE'
#!/bin/bash
[ ! -f "$CTL/instant-timeout" ] || [ "$1" != 99 ] || exit 0
exec /bin/sleep "$@"
FAKE
export PATH="$TMP/fakebin:$PATH"

SKILL_REL=.claude/skills/verify-app
N=0
RD="" CTL=""

write_script() {
  local dir="$1" name="$2"
  shift 2
  mkdir -p "$dir/scripts"
  {
    printf '#!/bin/bash\nROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"\n'
    printf 'echo "%s" >>"$CTL/trace"\n' "$name"
    cat
  } | stub_install "$dir/scripts" "$name.sh"
}

add_skill() {
  local dir="$RD/.claude/skills/verify-$1"
  mkdir -p "$dir"
  printf -- '---\nname: verify-%s\ndescription: fake\n---\n' "$1" >"$dir/SKILL.md"
  write_script "$dir" launch <<'S'
[ ! -f "$CTL/fail-launch" ] || exit 1
mkdir -p "$ROOT/.verify-evidence/.state"
echo secret-key >"$ROOT/.verify-evidence/.state/admin.key"
echo "READY url=http://127.0.0.1:1"
S
  write_script "$dir" doctor <<'S'
[ ! -f "$CTL/fail-doctor" ] || { echo "doctor says no" >&2; exit 3; }
echo "ok pid alive"
S
  write_script "$dir" drive-main <<'S'
[ ! -f "$CTL/fail-drive" ] || { echo "drive broke" >&2; exit 7; }
if [ -f "$CTL/sleep-drive" ]; then
  sleep 30 &
  echo $! >"$CTL/child.pid"
  echo $$ >"$CTL/drive.pid"
  wait
fi
if [ -f "$CTL/no-evidence" ]; then
  echo "PASS main (wrote nothing)"
  exit 0
fi
if [ -f "$CTL/fixed-name" ]; then
  echo new >"$ROOT/.verify-evidence/shot.png"
  echo "PASS main (fixed name)"
  exit 0
fi
if [ -f "$CTL/awkward-names" ]; then
  mkdir -p "$ROOT/.verify-evidence/my run [2]"
  echo a >"$ROOT/.verify-evidence/Screenshot 1.png"
  echo b >"$ROOT/.verify-evidence/a*b?.png"
  echo c >"$ROOT/.verify-evidence/-n.png"
  echo d >"$ROOT/.verify-evidence/my run [2]/shot 2.png"
  echo "PASS main (awkward names)"
  exit 0
fi
mkdir -p "$ROOT/.verify-evidence/run1"
echo png >"$ROOT/.verify-evidence/run1/shot.png"
echo "PASS main"
S
  write_script "$dir" cleanup <<'S'
[ ! -f "$CTL/eat-evidence" ] || rm -rf "$ROOT/.verify-evidence"
echo "stopped"
S
}

commit_all() {
  git -C "$RD" add -A
  git -C "$RD" commit -q -m fixture
}

new_repo() {
  N=$((N + 1))
  RD="$TMP/repo$N"
  CTL="$TMP/ctl$N"
  export CTL
  mkdir -p "$RD" "$CTL"
  git -C "$RD" init -q
  git -C "$RD" config user.email t@example.com
  git -C "$RD" config user.name t
  printf '.verify-evidence/\n' >"$RD/.gitignore"
  echo readme >"$RD/README"
  [ "${1:-skill}" = noskill ] || add_skill app
  commit_all
}

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$(cd "$RD" && /bin/bash "$VERIFY" "$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

receipt_file() { ls "$RD"/.claude/team/verify/*.json 2>/dev/null | head -n 1; }
rj() { jq -r "$1" "$(receipt_file)"; }
rjt() { jq -e "$1" "$(receipt_file)" >/dev/null; }
step() { jq -c --arg n "$1" '.steps[] | select(.name == $n)' "$(receipt_file)"; }
step_field() { jq -r --arg n "$1" ".steps[] | select(.name == \$n) | $2" "$(receipt_file)"; }
trace() { paste -sd' ' "$CTL/trace" 2>/dev/null || true; }
count_trace() { grep -cx "$1" "$CTL/trace" 2>/dev/null || true; }
no_receipt() { [ -z "$(receipt_file)" ]; }
all_exist() { local p; while IFS= read -r p; do [ -e "$RD/$p" ] || return 1; done; }

echo "-- usage"
new_repo
run --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: dnw-verify"
check "--help names the exit codes" has "$OUT" "no verify skill"
run --bogus
check "unknown flag exits 2" eq "$RC" 2
run
check "no --feature exits 2" eq "$RC" 2
check "no --feature names the flag" has "$ERR" "--feature"
check "no --feature runs nothing" eq "$(trace)" ""
run --feature
check "--feature without a value exits 2" eq "$RC" 2
run --feature x --timeout abc
check "a bad --timeout exits 2" eq "$RC" 2
check "a bad --timeout runs nothing" eq "$(trace)" ""
mkdir -p "$TMP/plain"
RC=0
OUT="$(cd "$TMP/plain" && GIT_CEILING_DIRECTORIES="$TMP" /bin/bash "$VERIFY" --check 2>"$TMP/err")" || RC=$?
check "outside a git repo exits 2" eq "$RC" 2
check "outside a git repo says so" has "$(cat "$TMP/err")" "not a git repository"

echo "-- discovery"
new_repo
run --check
check "--check with a skill exits 0" eq "$RC" 0
check "--check prints the skill path" has "$OUT" "verify skill: $SKILL_REL"
check "--check runs no script" eq "$(trace)" ""
check "--check writes no receipt" no_receipt
new_repo noskill
run --check
check "--check without a skill exits 1" eq "$RC" 1
check "--check without a skill says so" has "$OUT" "no verify skill"
mkdir -p "$RD/.claude/skills/verify-half/scripts"
write_script "$RD/.claude/skills/verify-half" launch <<<"exit 0"
run --check
check "a verify directory without SKILL.md is not a skill" eq "$RC" 1
mkdir -p "$RD/.claude/skills/tighten"
echo x >"$RD/.claude/skills/tighten/SKILL.md"
run --check
check "a skill not named verify-* is not a verify skill" eq "$RC" 1

echo "-- no skill"
new_repo noskill
run --feature "anything"
check "no skill exits 3" eq "$RC" 3
check "no skill says no verify skill on stderr" has "$ERR" "no verify skill"
check "no skill prints nothing on stdout" eq "$OUT" ""
check "no skill writes no receipt" no_receipt
check "no skill creates no receipt directory" test ! -e "$RD/.claude/team/verify"

echo "-- several skills"
new_repo
add_skill web
commit_all
run --feature "x"
check "two skills and no --skill exits 2" eq "$RC" 2
check "two skills: both listed" has "$ERR" "verify-web"
check "two skills: nothing ran" eq "$(trace)" ""
run --feature "x" --skill web
check "--skill web runs verify-web" eq "$RC" 0
check "--skill web receipt names it" eq "$(rj .skill)" ".claude/skills/verify-web"
run --feature "x" --skill nope
check "--skill with an unknown name exits 2" eq "$RC" 2

echo "-- passing run"
new_repo
HEAD_SHA="$(git -C "$RD" rev-parse HEAD)"
run --feature "export keeps column order"
check "passing run exits 0" eq "$RC" 0
check "a passing run prints nothing on stderr" eq "$ERR" ""
check "scripts ran in order, cleanup last" eq "$(trace)" "launch doctor drive-main cleanup"
check "one receipt written" eq "$(ls "$RD"/.claude/team/verify/*.json | wc -l | tr -d ' ')" 1
check "receipt name is a UTC timestamp" bash -c 'basename "$1" | grep -Eq "^[0-9]{8}T[0-9]{6}Z\.json$"' _ "$(receipt_file)"
check "receipt holds the feature" eq "$(rj .feature)" "export keeps column order"
check "receipt holds git HEAD" eq "$(rj .commit)" "$HEAD_SHA"
check "clean tree: dirty is false" rjt '.dirty == false'
check "receipt names the skill" eq "$(rj .skill)" "$SKILL_REL"
check "receipt has started and ended" rjt '(.started | test("^[0-9]{4}-")) and (.ended | test("^[0-9]{4}-"))'
check "steps in order" eq "$(rj '[.steps[].name] | join(" ")')" "launch doctor drive-main evidence cleanup"
check "every step is ok" rjt 'all(.steps[]; .status == "ok")'
check "every step records exit 0" rjt 'all(.steps[]; .exit == 0)'
check "step records its script" eq "$(step_field launch .script)" "$SKILL_REL/scripts/launch.sh"
check "step records seconds" rjt 'all(.steps[]; .seconds | type == "number")'
check "step logs exist" bash -c 'jq -r ".steps[] | select(.log != null) | .log" "$1" | while read -r p; do [ -s "$2/$p" ] || exit 1; done' _ "$(receipt_file)" "$RD"
check "launch output kept in its log" has "$(cat "$RD/$(step_field launch .log)")" "READY url="
check "overall_exit 0" rjt '.overall_exit == 0'
check "result pass" eq "$(rj .result)" pass
check "a run with nothing to move aside lists no leftover" rjt '.leftover == []'
check "a run with nothing to move aside makes no leftover directory" test ! -e "$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)leftover"
check "summary does not mention moved evidence" lacks "$OUT" "moved aside"
check "evidence lists the screenshot" rjt '.evidence | any(endswith("run1/shot.png"))'
check "every evidence path exists" bash -c 'jq -r ".evidence[]" "$1" | while read -r p; do [ -e "$2/$p" ] || exit 1; done' _ "$(receipt_file)" "$RD"
check "no absolute path in the receipt" bash -c '! grep -q "$1" "$2"' _ "$TMP" "$(receipt_file)"
check "summary says PASS" has "$OUT" "PASS"
check "summary names the feature" has "$OUT" "export keeps column order"
check "summary names the short commit" has "$OUT" "$(git -C "$RD" rev-parse --short HEAD)"
check "summary lists each step" bash -c 'for s in launch doctor drive-main evidence cleanup; do grep -q "$s" <<<"$1" || exit 1; done' _ "$OUT"
check "summary names the receipt" has "$OUT" ".claude/team/verify/"
check "summary lists the evidence path" has "$OUT" "run1/shot.png"

echo "-- evidence survives cleanup"
new_repo
touch "$CTL/eat-evidence"
run --feature "eaten"
check "the fake cleanup deleted the skill's own evidence" test ! -e "$RD/.verify-evidence"
check "run still passes" eq "$RC" 0
check "kept evidence exists after cleanup" test -f "$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)evidence/run1/shot.png"
check "receipt lists it and it exists" bash -c 'jq -r ".evidence[]" "$1" | grep -q "run1/shot.png" && jq -r ".evidence[]" "$1" | while read -r p; do [ -e "$2/$p" ] || exit 1; done' _ "$(receipt_file)" "$RD"
check "state files are never kept" bash -c '! find "$1/.claude/team/verify" -name admin.key | grep -q .' _ "$RD"
check "state files are not listed" bash -c '! grep -q admin.key "$1"' _ "$(receipt_file)"
new_repo
mkdir -p "$RD/.verify-evidence/old-run"
echo old >"$RD/.verify-evidence/old-run/old.png"
run --feature "earlier runs"
KEPT="$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)"
check "an earlier run's evidence is not claimed" rjt '.evidence | all(contains("old-run") | not)'
check "an earlier run's evidence is not copied as this run's" test ! -e "${KEPT}evidence/old-run"
check "an earlier run's evidence is moved aside, not deleted" test -f "${KEPT}leftover/old-run/old.png"
check "the receipt names what was moved aside" eq "$(rj '.leftover | join(" ")')" "old-run"
check "the old evidence no longer sits in the evidence root" test ! -e "$RD/.verify-evidence/old-run"
check "this run's evidence is" rjt '.evidence | any(endswith("run1/shot.png"))'
check "the summary says what was moved aside" has "$OUT" "earlier evidence moved aside: old-run"
new_repo
mkdir -p "$RD/.verify-evidence/old-run"
touch "$CTL/fail-mv"
run --feature "cannot move aside"
check "a failed move aside exits 2" eq "$RC" 2
check "a failed move aside says what failed" has "$ERR" "cannot move earlier evidence"
check "nothing launched after a failed move aside" eq "$(trace)" ""
check "no receipt after a failed move aside" no_receipt
check "the earlier evidence is untouched" test -f "$RD/.verify-evidence/old-run" -o -d "$RD/.verify-evidence/old-run"

echo "-- evidence is from this run only"
new_repo
mkdir -p "$RD/.verify-evidence"
echo old >"$RD/.verify-evidence/shot.png"
touch "$CTL/no-evidence"
run --feature "stale file, nothing new"
KEPT="$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)"
check "a leftover fixed-name file does not make a run pass" eq "$RC" 1
check "the evidence step is none" eq "$(step_field evidence .status)" none
check "the evidence step says why" has "$(step_field evidence .reason)" "no evidence"
check "the result is fail" eq "$(rj .result)" fail
check "overall_exit is 1" rjt '.overall_exit == 1'
check "the leftover file is not claimed as evidence" rjt '.evidence | all(endswith("shot.png") | not)'
check "the leftover file is kept apart" eq "$(cat "${KEPT}leftover/shot.png")" old
check "cleanup still ran" eq "$(count_trace cleanup)" 1
check "summary says FAIL" has "$OUT" "FAIL"
check "summary names the missing evidence" has "$OUT" "no evidence"
new_repo
mkdir -p "$RD/.verify-evidence"
echo old >"$RD/.verify-evidence/shot.png"
touch "$CTL/fixed-name"
run --feature "same name overwritten"
KEPT="$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)"
check "an overwritten fixed-name file passes" eq "$RC" 0
check "the new file is claimed" rjt '.evidence | any(endswith("evidence/shot.png"))'
check "the kept copy holds this run's bytes" eq "$(cat "${KEPT}evidence/shot.png")" new
check "the old bytes are kept apart" eq "$(cat "${KEPT}leftover/shot.png")" old
check "the old file is not listed as evidence" rjt '.evidence | all(contains("leftover") | not)'
new_repo
touch "$CTL/no-evidence"
run --feature "nothing written at all"
check "a run that writes no evidence exits 1" eq "$RC" 1
check "state files alone are not evidence" eq "$(step_field evidence .status)" none
check "the none step has a null exit" eq "$(step_field evidence .exit)" null
check "every other step is ok" rjt '[.steps[] | select(.name != "evidence") | .status] | all(. == "ok")'
check "the summary line for the step shows none" has "$OUT" "evidence  none"

echo "-- awkward evidence names"
new_repo
touch "$CTL/awkward-names"
run --feature "names with spaces and glob characters"
KEPT="$(ls -d "$RD"/.claude/team/verify/*/ | head -n 1)"
check "spaces and glob characters in names still pass" eq "$RC" 0
check "the evidence step is ok" eq "$(step_field evidence .status)" ok
check "a name with a space is copied" eq "$(cat "${KEPT}evidence/Screenshot 1.png")" a
check "a name with glob characters is copied" eq "$(cat "${KEPT}evidence/a*b?.png")" b
check "a leading dash name is copied" eq "$(cat "${KEPT}evidence/-n.png")" c
check "a directory with spaces and brackets is copied whole" eq "$(cat "${KEPT}evidence/my run [2]/shot 2.png")" d
check "each awkward path is listed once, whole" rjt '[.evidence[] | select(contains("evidence/"))] | length == 4'
check "every listed path exists" bash -c 'jq -r ".evidence[]" "$1" | while IFS= read -r p; do [ -e "$2/$p" ] || exit 1; done' _ "$(receipt_file)" "$RD"
check "the glob did not expand into other names" bash -c '[ "$(find "$1/evidence" -type f | wc -l | tr -d " ")" = 4 ]' _ "$KEPT"

echo "-- failing steps"
new_repo
touch "$CTL/fail-doctor"
run --feature "doctor fails"
check "failing doctor exits 1" eq "$RC" 1
check "doctor recorded failed" eq "$(step_field doctor .status)" failed
check "doctor exit code recorded" eq "$(step_field doctor .exit)" 3
check "doctor output kept" has "$(cat "$RD/$(step_field doctor .log)")" "doctor says no"
check "drive recorded not-run with a reason" eq "$(step_field drive-main '.status + " " + .reason')" "not-run doctor failed"
check "not-run has a null exit" eq "$(step_field drive-main .exit)" null
check "cleanup still ran" eq "$(count_trace cleanup)" 1
check "the drive never ran" eq "$(count_trace drive-main)" 0
check "cleanup recorded ok" eq "$(step_field cleanup .status)" ok
check "overall_exit non-zero" rjt '.overall_exit != 0'
check "result fail" eq "$(rj .result)" fail
check "summary says FAIL" has "$OUT" "FAIL"
new_repo
touch "$CTL/fail-drive"
run --feature "drive fails"
check "failing drive exits 1" eq "$RC" 1
check "drive recorded failed with exit 7" eq "$(step_field drive-main '.status + " " + (.exit | tostring)')" "failed 7"
check "cleanup ran after a failing drive" eq "$(count_trace cleanup)" 1
check "the evidence step records none when the drive wrote nothing" eq "$(step_field evidence .status)" none
check "result fail after a failing drive" eq "$(rj .result)" fail
new_repo
touch "$CTL/fail-launch"
run --feature "launch fails"
check "failing launch exits 1" eq "$RC" 1
check "launch recorded failed" eq "$(step_field launch .status)" failed
check "doctor not-run after a failed launch" eq "$(step_field doctor .status)" not-run
check "drive not-run after a failed launch" eq "$(step_field drive-main .status)" not-run
check "cleanup runs after a failed launch" eq "$(count_trace cleanup)" 1

echo "-- missing steps"
new_repo
trash_file() { mv "$1" "$TMP/gone.$N.$(basename "$1")"; }
trash_file "$RD/$SKILL_REL/scripts/cleanup.sh"
run --feature "no cleanup"
check "missing cleanup exits 1" eq "$RC" 1
check "missing cleanup is named in the receipt" eq "$(step_field cleanup '.status + " " + (.exit | tostring)')" "missing null"
check "the other steps still ran" eq "$(trace)" "launch doctor drive-main"
check "missing cleanup fails the result" eq "$(rj .result)" fail
new_repo
trash_file "$RD/$SKILL_REL/scripts/drive-main.sh"
run --feature "no drive"
check "no drive script exits 1" eq "$RC" 1
check "the missing drive is a step" eq "$(step_field drive .status)" missing
check "cleanup still ran" eq "$(count_trace cleanup)" 1
new_repo
trash_file "$RD/$SKILL_REL/scripts/launch.sh"
run --feature "no launch"
check "missing launch exits 1" eq "$RC" 1
check "missing launch is a step" eq "$(step_field launch .status)" missing
check "nothing after a missing launch ran except cleanup" eq "$(trace)" "cleanup"
new_repo
fx_unshare "$RD/$SKILL_REL/scripts/launch.sh"
chmod -x "$RD/$SKILL_REL/scripts/launch.sh"
run --feature "not executable"
check "a script without the execute bit exits 1" eq "$RC" 1
check "it is failed with exit 126" eq "$(step_field launch '.status + " " + (.exit | tostring)')" "failed 126"
check "the shell's error is in the log" has "$(cat "$RD/$(step_field launch .log)")" "ermission denied"
new_repo
write_script "$RD/$SKILL_REL" drive-second <<'S'
echo "second drive"
S
commit_all
run --feature "two drives"
check "drive-* scripts all run in name order" eq "$(trace)" "launch doctor drive-main drive-second cleanup"
check "both drives are steps" eq "$(rj '[.steps[].name] | join(" ")')" "launch doctor drive-main drive-second evidence cleanup"
new_repo
write_script "$RD/$SKILL_REL" drive <<'S'
echo "plain drive"
S
commit_all
run --feature "drive.sh"
check "drive.sh runs before drive-*.sh" eq "$(trace)" "launch doctor drive drive-main cleanup"
new_repo
touch "$CTL/fail-cp" "$CTL/eat-evidence"
run --feature "copy fails"
check "an evidence copy failure exits 1" eq "$RC" 1
check "the evidence step is failed" eq "$(step_field evidence .status)" failed
check "cleanup still ran after an evidence failure" eq "$(count_trace cleanup)" 1

echo "-- timeout"
new_repo
touch "$CTL/sleep-drive"
start=$SECONDS
run --feature "hangs" --timeout 1
elapsed=$((SECONDS - start))
check "a hanging drive is cut off quickly (took ${elapsed}s)" test "$elapsed" -le 10
check "timeout exits 1" eq "$RC" 1
check "a timeout leaves no shell job noise on stderr (got: $ERR)" eq "$ERR" ""
check "drive recorded timeout with exit 124" eq "$(step_field drive-main '.status + " " + (.exit | tostring)')" "timeout 124"
check "the drive's child process is gone" bash -c '! kill -0 "$(cat "$1/child.pid")" 2>/dev/null' _ "$CTL"
check "cleanup ran after a timeout" eq "$(count_trace cleanup)" 1
check "result fail after a timeout" eq "$(rj .result)" fail
new_repo
DNW_VERIFY_TIMEOUT=1 run --feature "x"
check "default timeout is read from DNW_VERIFY_TIMEOUT" eq "$RC" 0
noisy=0 wrong=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  new_repo
  touch "$CTL/sleep-drive" "$CTL/instant-timeout"
  run --feature "races" --timeout 99
  [ -z "$ERR" ] || noisy=$((noisy + 1))
  [ "$RC" -eq 1 ] || wrong=$((wrong + 1))
done
check "a timeout that fires at once never prints job noise (20 runs)" eq "$noisy" 0
check "a timeout that fires at once always exits 1 (20 runs)" eq "$wrong" 0
noisy=0 wrong=0 seen=""
rm -f "$CTL/instant-timeout"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  new_repo
  touch "$CTL/sleep-drive"
  run --feature "drive race" --timeout 1
  [ -z "$ERR" ] || { noisy=$((noisy + 1)); seen="${seen}<${ERR}>"; }
  [ "$RC" -eq 1 ] || wrong=$((wrong + 1))
done
check "a drive killed by the timeout never prints job noise (10 runs; saw: $seen)" eq "$noisy" 0
check "a drive killed by the timeout always exits 1 (10 runs)" eq "$wrong" 0

echo "-- dirty tree and feature text"
new_repo
echo more >>"$RD/README"
run --feature "dirty"
check "an uncommitted change sets dirty" rjt '.dirty == true'
new_repo
FEATURE=$'say "hi" \\ back\nslash'
run --feature "$FEATURE"
check "awkward feature text exits 0" eq "$RC" 0
check "receipt is still valid JSON" rjt '.feature | type == "string"'
check "feature keeps quotes and backslash, newline becomes a space" eq "$(rj .feature)" 'say "hi" \ back slash'

echo "-- git hygiene"
new_repo
run --feature "hygiene"
check "git status is clean after a run" eq "$(git -C "$RD" status --porcelain)" ""
check "info/exclude names the receipt path" eq "$(grep -cxF '.claude/team/verify/' "$RD/.git/info/exclude")" 1
run --feature "second run"
check "a second run adds no duplicate exclude" eq "$(grep -cxF '.claude/team/verify/' "$RD/.git/info/exclude")" 1
check "two receipts after two runs" eq "$(ls "$RD"/.claude/team/verify/*.json | wc -l | tr -d ' ')" 2
check "git status still clean" eq "$(git -C "$RD" status --porcelain)" ""
new_repo
printf '.claude/team/\n' >"$RD/.git/info/exclude"
run --feature "already ignored"
check "an already ignored path is left alone" eq "$(grep -c verify "$RD/.git/info/exclude" || true)" 0
new_repo
git -C "$RD" worktree add -q --detach "$TMP/wt$N" HEAD
RC=0
OUT="$(cd "$TMP/wt$N" && /bin/bash "$VERIFY" --feature "in a worktree" 2>"$TMP/err")" || RC=$?
check "a linked worktree run exits 0" eq "$RC" 0
check "a linked worktree stays clean" eq "$(git -C "$TMP/wt$N" status --porcelain)" ""
check "the receipt lands in the worktree" test -n "$(ls "$TMP"/wt$N/.claude/team/verify/*.json 2>/dev/null)"

echo "-- interrupt"
new_repo
touch "$CTL/sleep-drive"
(cd "$RD" && exec /bin/bash "$VERIFY" --feature "interrupted") >"$TMP/int.out" 2>"$TMP/int.err" &
vpid=$!
n=0
while [ ! -s "$CTL/drive.pid" ] && [ "$n" -lt 100 ]; do
  sleep 0.1
  n=$((n + 1))
done
kill -TERM "$vpid"
RC=0
wait "$vpid" || RC=$?
check "TERM exits 143" eq "$RC" 143
check "cleanup ran once on interrupt" eq "$(count_trace cleanup)" 1
check "no receipt for an interrupted run" no_receipt
check "the drive's child is gone after an interrupt" bash -c '! kill -0 "$(cat "$1/child.pid")" 2>/dev/null' _ "$CTL"

echo "-- group-directed TERM"
new_repo
touch "$CTL/sleep-drive"
set -m
(cd "$RD" && exec /bin/bash "$VERIFY" --feature "group term") >"$TMP/grp.out" 2>"$TMP/grp.err" &
gpid=$!
set +m
n=0
while [ ! -s "$CTL/drive.pid" ] && [ "$n" -lt 100 ]; do
  sleep 0.1
  n=$((n + 1))
done
kill -TERM -- "-$gpid"
RC=0
wait "$gpid" || RC=$?
check "a group-directed TERM exits 143" eq "$RC" 143
check "a group-directed TERM runs cleanup once" eq "$(count_trace cleanup)" 1
check "a group-directed TERM leaves no receipt" no_receipt
check "a group-directed TERM leaves no drive child" bash -c '! kill -0 "$(cat "$1/child.pid")" 2>/dev/null' _ "$CTL"

echo "-- documentation states the limit"
TEAM_DOC="$(cat "$REPO/docs/team.md")"
check "docs/team.md says dnw-verify is not a sandbox" has "$TEAM_DOC" "not a sandbox"
check "docs/team.md says the engineer can author verify scripts" has "$TEAM_DOC" "author or edit verify scripts"
check "docs/team.md names the trust it matches" has "$TEAM_DOC" "\`make\`, \`npm\` and \`./tests/*\`"
check "docs/team.md no longer claims a direct call is the only exposure" lacks "$TEAM_DOC" "so a direct call is denied"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
