#!/bin/bash
# shellcheck disable=SC2016 # check commands and patterns hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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
trap 'chmod -R u+rwx "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
. "$REPO/bin/team-dispatch"
set +e

STATE="$TMP/state"
RUNS="$STATE/runs"
SCRATCH="$TMP/scratch"
KEY=o__app__1
IO="$RUNS/$KEY.io"
OUTSIDE="$TMP/outside"
mkdir -p "$RUNS" "$SCRATCH" "$OUTSIDE"
quiet() { "$@" 2>/dev/null; }

finishes() {
  local secs="$1" pid i=0
  shift
  "$@" >/dev/null 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -gt $((secs * 10)) ]; then
      kill -9 "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 1
    fi
    sleep 0.1
  done
  wait "$pid" 2>/dev/null
  return 0
}

fresh_io() {
  rm -rf "$IO" "$OUTSIDE"
  mkdir -p "$IO" "$OUTSIDE/dir"
  printf 'original' >"$OUTSIDE/file"
}
outside_untouched() {
  [ "$(cat "$OUTSIDE/file")" = original ] && [ -z "$(ls -A "$OUTSIDE/dir")" ] && [ "$(ls "$OUTSIDE" | sort | tr '\n' ' ')" = "dir file " ]
}
refused() { ! "$@" 2>/dev/null; }
regular_with() { [ -f "$1" ] && [ ! -L "$1" ] && grep -qF -- "$2" "$1"; }

ISSUE_JSON='{"title":"A title","body":"The issue body"}'
printf 'The answer text\n' >"$SCRATCH/answer.txt"
FENCE="$(team_fence)"

place_issue() { write_issue_file "$IO"; }
place_answer() { write_answers "$IO" answer; }

for target in issue:place_issue:'The issue body' answer:place_answer:'The answer text'; do
  IFS=: read -r name fn want <<<"$target"
  file="$IO/$name.md"

  fresh_io
  ln -s "$OUTSIDE/file" "$file"
  quiet "$fn"
  check "$name.md: a link to a file is replaced by a regular file" regular_with "$file" "$want"
  check "$name.md: a link to a file leaves its target alone" outside_untouched

  fresh_io
  ln -s "$OUTSIDE/dir" "$file"
  quiet "$fn"
  check "$name.md: a link to a directory is replaced by a regular file" regular_with "$file" "$want"
  check "$name.md: a link to a directory leaves the directory empty" outside_untouched

  fresh_io
  mkdir -p "$file/inner"
  printf 'x' >"$file/inner/x"
  quiet "$fn"
  check "$name.md: a real directory is replaced by a regular file" regular_with "$file" "$want"

  fresh_io
  ln -s "$OUTSIDE/file" "$file.tmp.$$"
  quiet "$fn"
  check "$name.md: a link at the old temporary name leaves its target alone" outside_untouched
  check "$name.md: a link at the old temporary name still gets the file" regular_with "$file" "$want"

  fresh_io
  ln -s "$OUTSIDE/dir" "$file.tmp.$$"
  quiet "$fn"
  check "$name.md: a directory link at the old temporary name stays empty" outside_untouched
  check "$name.md: the file is fenced" has "$(head -n 1 "$file")" "<<<$FENCE"
done

echo "-- the helpers"
fresh_io
check "team_dir_plain: a real directory below the root is accepted" quiet team_dir_plain "$IO" "$STATE"
check "team_dir_plain: a path outside the root is refused" refused team_dir_plain "$OUTSIDE/dir" "$STATE"
ln -s "$OUTSIDE/dir" "$IO/sub"
check "team_dir_plain: a link inside the chain is refused" refused team_dir_plain "$IO/sub" "$STATE"
check "team_dir_plain: a missing directory is refused" refused team_dir_plain "$IO/none" "$STATE"
printf 'x' >"$TMP/psrc"
check "team_place_file: a destination below a link is refused" refused team_place_file "$TMP/psrc" "$IO/sub/f"
check "team_place_file: a missing source is refused" refused team_place_file "$TMP/none" "$IO/f"
ln -s "$OUTSIDE/file" "$TMP/psrc.link"
check "team_place_file: a linked source is refused" refused team_place_file "$TMP/psrc.link" "$IO/f"
check "team_place_file: leaves the outside alone" outside_untouched
check "team_read_file: a source below a link is refused" refused team_read_file "$IO/sub/file" "$TMP/rcopy" 100
check "team_read_file: a missing source is refused" refused team_read_file "$IO/none" "$TMP/rcopy" 100
check "team_read_file: a bad limit is refused" refused team_read_file "$IO/f" "$TMP/rcopy" lots
fresh_io
mkdir -p "$IO/result.json/inner"
check "run_clear: a directory is removed" run_clear "$KEY" result.json budget-warned
check "run_clear: the directory is gone" test ! -e "$IO/result.json"
rm -rf "$IO"
ln -s "$OUTSIDE/dir" "$IO"
printf 'keep' >"$OUTSIDE/dir/result.json"
check "run_clear: a run directory that is a link is refused" refused run_clear "$KEY" result.json
check "run_clear: a run directory that is a link keeps the target" eq "$(cat "$OUTSIDE/dir/result.json")" keep

echo "-- the run directory itself"
fresh_io
rm -rf "$IO"
ln -s "$OUTSIDE/dir" "$IO"
quiet place_issue
rc=$?
check "a run directory that is a link refuses the issue file" test "$rc" -ne 0
check "a run directory that is a link leaves its target empty" outside_untouched
quiet place_answer
check "a run directory that is a link refuses the answer file" test "$?" -ne 0
check "a run directory that is a link leaves its target empty after both" outside_untouched

fresh_io
mv "$RUNS" "$RUNS.real"
ln -s "$OUTSIDE/dir" "$RUNS"
mkdir -p "$OUTSIDE/dir/$KEY.io"
quiet place_issue
check "a runs directory that is a link refuses the issue file" test "$?" -ne 0
check "a runs directory that is a link writes nothing through it" test -z "$(ls -A "$OUTSIDE/dir/$KEY.io")"
rm "$RUNS"
mv "$RUNS.real" "$RUNS"

echo "-- team_fenced_file"
src="$TMP/fsrc"
printf 'body\n' >"$src"
fresh_io
ln -s "$OUTSIDE/dir" "$IO/f"
quiet team_fenced_file "$src" "$IO/f" "$FENCE"
check "team_fenced_file: a link to a directory is replaced" regular_with "$IO/f" body
check "team_fenced_file: the directory stays empty" outside_untouched
fresh_io
ln -s "$OUTSIDE/file" "$IO/f.tmp.$$"
quiet team_fenced_file "$src" "$IO/f" "$FENCE"
check "team_fenced_file: a link at the old temporary name is left alone" outside_untouched
check "team_fenced_file: nothing is left beside the file" eq "$(ls "$IO" | tr '\n' ' ')" "f f.tmp.$$ "
printf 'x%sx\n' "$FENCE" >"$TMP/coll"
quiet team_fenced_file "$TMP/coll" "$IO/g" "$FENCE"
check "team_fenced_file: a collision still returns the fence code" eq "$?" "$TEAM_EXIT_FENCE_COLLISION"
check "team_fenced_file: a collision places nothing" test ! -e "$IO/g"

echo "-- reading result.json and HANDOFF.md"
CONCLUDED=""
CALLED=""
conclude() { CONCLUDED="$2:$3"; }
finalize_pr() { CALLED=pr; }
answer_question() { CALLED=question; }
rec_get() { printf 0; }
record_denials() { :; }
no_result_reason() { printf 'no result file'; }
finalize() { CONCLUDED="" CALLED=""; finalize_result "$KEY" o/app "$TMP/wt" 2>"$TMP/finalize.err"; }

fresh_io
printf '{"status":"blocked","reason":"the reason"}' >"$IO/result.json"
finalize
check "result.json: a regular file is read" eq "$CONCLUDED" "blocked:the reason"

fresh_io
printf '{"status":"blocked","reason":"from outside"}' >"$OUTSIDE/file"
ln -s "$OUTSIDE/file" "$IO/result.json"
finalize
check "result.json: a link to a file is not read" eq "$CONCLUDED" "failed:no result file"
check "result.json: a refused link is logged" has "$(cat "$TMP/finalize.err")" "refused"
check "result.json: a refused link leaves its target alone" eq "$(cat "$OUTSIDE/file")" '{"status":"blocked","reason":"from outside"}'

fresh_io
mkfifo "$IO/result.json"
check "result.json: a pipe does not hang" finishes 5 finalize
finalize
check "result.json: a pipe is treated as missing" eq "$CONCLUDED" "failed:no result file"

fresh_io
mkdir "$IO/result.json"
finalize
check "result.json: a directory is treated as missing" eq "$CONCLUDED" "failed:no result file"

fresh_io
head -c 400000 /dev/zero | tr '\0' ' ' >"$IO/result.json"
finalize
check "result.json: an oversize file is treated as missing" eq "$CONCLUDED" "failed:no result file"

fresh_io
printf '{"status":"pr","pr":"https://github.com/o/app/pull/1"}' >"$IO/result.json"
ln "$IO/result.json" "$OUTSIDE/second-name"
finalize
check "result.json: a file with a second name is treated as missing" eq "$CONCLUDED" "failed:no result file"

fresh_io
printf '{"status":"question","question":"why"}' >"$IO/result.json"
printf 'secret outside' >"$OUTSIDE/file"
ln -s "$OUTSIDE/file" "$IO/HANDOFF.md"
finalize
check "HANDOFF.md: a link to a file is not accepted for a question" eq "$CONCLUDED" "failed:question without HANDOFF.md"
check "HANDOFF.md: the question is not asked on a link" eq "$CALLED" ""

fresh_io
printf '{"status":"question","question":"why"}' >"$IO/result.json"
mkfifo "$IO/HANDOFF.md"
check "HANDOFF.md: a pipe does not hang" finishes 5 finalize
finalize
check "HANDOFF.md: a pipe is treated as missing" eq "$CONCLUDED" "failed:question without HANDOFF.md"

fresh_io
printf '{"status":"handoff"}' >"$IO/result.json"
ln -s "$OUTSIDE/file" "$IO/HANDOFF.md"
finalize
check "HANDOFF.md: a link to a file is not accepted for a handoff" eq "$CONCLUDED" "failed:handoff without HANDOFF.md"

fresh_io
printf '{"status":"handoff"}' >"$IO/result.json"
printf 'commit: abc\nnext: more\n' >"$IO/HANDOFF.md"
finalize
check "HANDOFF.md: a regular file is accepted for a handoff" eq "$CONCLUDED" "handoff:"

fresh_io
printf '{"status":"question","question":"why"}' >"$IO/result.json"
printf 'commit: abc\nnext: more\n' >"$IO/HANDOFF.md"
answer_question() { cat "$(handoff_copy)" >"$TMP/handoff.seen"; CALLED=question; }
finalize
check "HANDOFF.md: the content arrives through the copy" eq "$(cat "$TMP/handoff.seen")" "$(printf 'commit: abc\nnext: more')"

fresh_io
printf '{"status":"pr","pr":"https://github.com/o/app/pull/1"}' >"$IO/result.json"
finalize_pr() { CALLED=pr; cat "$(result_copy)" >"$TMP/result.seen"; }
finalize
check "result.json: the copy is what the pr step reads" eq "$(jq -r .pr "$TMP/result.seen")" "https://github.com/o/app/pull/1"

fresh_io
printf '{"status":"blocked","reason":"x"}' >"$IO/result.json"
rm -rf "$IO"
ln -s "$OUTSIDE/dir" "$IO"
printf '{"status":"blocked","reason":"from the link"}' >"$OUTSIDE/dir/result.json"
finalize
check "a run directory that is a link is not read" eq "$CONCLUDED" "failed:no result file"

echo "-- the worktree pointer and entry files"
fresh_io
GATE_GITDIR="/state/common/worktrees/wt"
WT="$TMP/wt"
rm -rf "$WT"
mkdir -p "$WT"
printf 'gitdir: %s' "$GATE_GITDIR" >"$WT/.git"
check "pointer: a regular file with the pointer is accepted" gate_pointer_ok "$WT"
rm -f "$WT/.git"
printf 'gitdir: %s' "$GATE_GITDIR" >"$OUTSIDE/file"
ln -s "$OUTSIDE/file" "$WT/.git"
check "pointer: a link is refused" refused gate_pointer_ok "$WT"
rm -f "$WT/.git"
mkfifo "$WT/.git"
check "pointer: a pipe does not hang" finishes 5 gate_pointer_ok "$WT"
check "pointer: a pipe is refused" refused gate_pointer_ok "$WT"

COMMON="$TMP/common"
rm -rf "$COMMON"
mkdir -p "$COMMON/worktrees/one"
git_common_dir() { printf '%s' "$COMMON"; }
REPOS="$TMP/repos"
mkdir -p "$WT.real"
rm -rf "$WT"
mkdir -p "$WT"
printf '%s/.git' "$WT" >"$COMMON/worktrees/one/gitdir"
gate_find_gitdir "$WT" o/app 2>/dev/null
check "entry: a regular gitdir file is matched" test -n "$GATE_GITDIR"
rm -f "$COMMON/worktrees/one/gitdir"
printf '%s/.git' "$WT" >"$OUTSIDE/file"
ln -s "$OUTSIDE/file" "$COMMON/worktrees/one/gitdir"
gate_find_gitdir "$WT" o/app 2>/dev/null
check "entry: a linked gitdir file is not matched" eq "$?" 1
rm -f "$COMMON/worktrees/one/gitdir"
printf '%s/.git' "$WT" >"$OUTSIDE/dir/gitdir"
mv "$COMMON/worktrees" "$COMMON/worktrees.real"
ln -s "$OUTSIDE/dir" "$COMMON/worktrees"
mkdir "$OUTSIDE/dir/one"
printf '%s/.git' "$WT" >"$OUTSIDE/dir/one/gitdir"
gate_find_gitdir "$WT" o/app 2>/dev/null
check "entry: a worktrees directory that is a link is not used" eq "$?" 1
rm -rf "$COMMON/worktrees" "$OUTSIDE/dir/one" "$OUTSIDE/dir/gitdir"
mv "$COMMON/worktrees.real" "$COMMON/worktrees"
mkfifo "$COMMON/worktrees/one/gitdir"
check "entry: a pipe does not hang" finishes 5 gate_find_gitdir "$WT" o/app

echo "-- the reap watcher"
reap() {
  local res="$1" delay="$2" lib="${3:-$REPO/bin/team-lib.sh}" self="$TMP/self.sh"
  rm -f "$TMP/self.called"
  printf '#!/bin/bash\ntouch "%s"\nexit 0\n' "$TMP/self.called" >"$self"
  chmod +x "$self"
  printf '0\n' >"$TMP/ex"
  bash -c "$REAP_WATCHER" team-reap "$TMP/ex" 1 "$self" 3 1 "$res" "$TMP/reap.log" "$delay" "$lib" "$RUN_FILE_MAX" "$STATE" >/dev/null 2>&1 &
  REAP_PID=$!
}
reap_stop() { kill "$REAP_PID" 2>/dev/null; wait "$REAP_PID" 2>/dev/null; pkill -P "$REAP_PID" 2>/dev/null; return 0; }

fresh_io
printf '{"status":"pr"}' >"$IO/result.json"
reap "$IO/result.json" 4
sleep 1.5
check "watcher: a regular pr result kicks a tick at once" test -e "$TMP/self.called"
reap_stop

fresh_io
printf '{"status":"pr"}' >"$OUTSIDE/file"
ln -s "$OUTSIDE/file" "$IO/result.json"
reap "$IO/result.json" 4
sleep 1.5
check "watcher: a linked result is not read, so the delay applies" test ! -e "$TMP/self.called"
reap_stop

fresh_io
mkfifo "$IO/result.json"
reap "$IO/result.json" 1
sleep 4
check "watcher: a pipe does not hang the watcher" test -e "$TMP/self.called"
reap_stop

fresh_io
printf '{"status":"pr"}' >"$IO/result.json"
reap "$IO/result.json" 4 "$TMP/no-such-lib.sh"
sleep 1.5
check "watcher: a missing library means the status is unread and the delay applies" test ! -e "$TMP/self.called"
reap_stop

fresh_io
printf '{"status":"pr"}' >"$IO/result.json"
mv "$RUNS" "$RUNS.real"
ln -s "$RUNS.real" "$RUNS"
reap "$IO/result.json" 4
sleep 1.5
check "watcher: a runs directory that is a link is not read, so the delay applies" test ! -e "$TMP/self.called"
reap_stop
rm "$RUNS"
mv "$RUNS.real" "$RUNS"

echo "-- the clone exclude file"
CL="$TMP/clone"
excl() { rm -rf "$CL"; mkdir -p "$CL/.git"; }
excl
clone_exclude "$CL" 2>/dev/null
check "exclude: a missing file gets the line" eq "$(cat "$CL/.git/info/exclude")" ".claude/team/"
printf 'build/\n' >"$CL/.git/info/exclude"
clone_exclude "$CL" 2>/dev/null
check "exclude: an existing file keeps its lines and gains one" eq "$(tr '\n' ' ' <"$CL/.git/info/exclude")" "build/ .claude/team/ "
clone_exclude "$CL" 2>/dev/null
check "exclude: a second pass adds nothing" eq "$(grep -c 'claude/team' "$CL/.git/info/exclude")" 1
excl
mkdir -p "$CL/.git/info"
fresh_io
ln -s "$OUTSIDE/file" "$CL/.git/info/exclude"
clone_exclude "$CL" 2>/dev/null
check "exclude: a link to a file is replaced and its target is left alone" outside_untouched
check "exclude: a link to a file still ends with the line" regular_with "$CL/.git/info/exclude" ".claude/team/"
excl
fresh_io
ln -s "$OUTSIDE/dir" "$CL/.git/info"
clone_exclude "$CL" 2>/dev/null
check "exclude: a link to a directory is replaced and the directory stays empty" outside_untouched
check "exclude: a link to a directory ends with a real directory and the line" regular_with "$CL/.git/info/exclude" ".claude/team/"
excl
mkdir -p "$CL/.git/info"
mkfifo "$CL/.git/info/exclude"
check "exclude: a pipe does not hang" finishes 5 clone_exclude "$CL"
clone_exclude "$CL" 2>/dev/null
check "exclude: a pipe is replaced by a file with the line" regular_with "$CL/.git/info/exclude" ".claude/team/"

echo "-- clearing fails"
if [ "$(id -u)" = 0 ]; then
  echo "ok   clearing: skipped as root"
else
  excl
  ln -s "$OUTSIDE/dir" "$CL/.git/info"
  chmod 0500 "$CL/.git"
  FAIL_REASON=""
  quiet clone_exclude "$CL"
  check "exclude: an info path that cannot be replaced fails" eq "$FAIL_REASON" "cannot replace $CL/.git/info"
  chmod 0700 "$CL/.git"
  rm -rf "$CL/.git/info"
  chmod 0500 "$CL/.git"
  FAIL_REASON=""
  quiet clone_exclude "$CL"
  check "exclude: an info directory that cannot be created fails" eq "$FAIL_REASON" "cannot use $CL/.git/info"
  chmod 0700 "$CL/.git"
  mkdir -p "$CL/.git/info"
  printf 'build/\n' >"$CL/.git/info/exclude"
  chmod 0500 "$CL/.git/info"
  FAIL_REASON=""
  quiet clone_exclude "$CL"
  check "exclude: a file that cannot be replaced fails" eq "$FAIL_REASON" "cannot write $CL/.git/info/exclude"
  check "exclude: the old file is kept when it cannot be replaced" eq "$(cat "$CL/.git/info/exclude")" "build/"
  chmod 0700 "$CL/.git/info"
  fresh_io
  printf 'old' >"$IO/result.json"
  chmod 0500 "$IO"
  check "team_clear_path: a path that cannot be removed fails" refused team_clear_path "$IO/result.json"
  check "team_place_file: a destination that cannot be cleared fails" refused team_place_file "$TMP/psrc" "$IO/result.json"
  check "run_clear: a path that cannot be removed fails" refused run_clear "$KEY" result.json
  check "the old content is still there" eq "$(cat "$IO/result.json")" old
  rec_get() { printf eng; }
  role_setup() { :; }
  compose_tools() { :; }
  team_record() { :; }
  eng_env_names() { :; }
  team_env_collect() { :; }
  eng_gh_env() { :; }
  ENG_SANDBOXED=false
  FAIL_REASON=""
  quiet spawn_run "$KEY" o/app 1 "$TMP/wt" keep
  check "spawn_run: a result file that cannot be cleared fails the launch" eq "$FAIL_REASON" "cannot clear the previous run files"
  chmod 0700 "$IO"
  rm -f "$IO/result.json"
  printf 'old' >"$IO/answer.md"
  chmod 0500 "$IO"
  FAIL_REASON=""
  quiet spawn_run "$KEY" o/app 1 "$TMP/wt" keep
  check "spawn_run: an answer file that cannot be cleared fails the launch" eq "$FAIL_REASON" "cannot clear the previous answer"
  chmod 0700 "$IO"
fi

echo "-- no direct access bypasses the helpers"
DISPATCH="$REPO/bin/team-dispatch"
io_lines() {
  grep -nE 'io_dir|\$io\b|\$\{io\}' "$DISPATCH" |
    grep -vE '^[0-9]+:(io_dir\(\)|[[:space:]]*(local .*)?io="\$\(io_dir "\$key"\)"$)' |
    grep -E '\[ !? ?-[a-zA-Z] |\bcat\b|\bjq\b|\bhead\b|\btail\b|\bgrep\b|\bcp\b|\bmv\b|\brm\b|\bln\b|\btouch\b|clip_file|[0-9]?>>?[[:space:]]*"[^"]*(io_dir|\$io|\$dir)' |
    grep -vE 'run_place|run_read|run_clear|run_dir_ok|rm -rf "\$io"|rm -rf "\$\(io_dir "\$key"\)"|rm -f "\$RUNS|--arg io "|^[0-9]+:Report the outcome in' || true
}
check "team-dispatch: no read or write of a run directory path outside the helpers" eq "$(io_lines)" ""
check "team-dispatch: result.json is read through the copy only" eq "$(grep -cE 'jq [^|]*"\$\(io_dir "\$key"\)/' "$DISPATCH")" 0
check "team-dispatch: no variable holds a path inside a run directory" eq "$(grep -cE '[a-z_]+="\$\(io_dir "\$[a-z0-9_]+"\)/|[a-z_]+="\$io/' "$DISPATCH")" 0
check "team-lib: team_fenced_file does not write the destination or a temporary name beside it" bash -c \
  '! sed -n "/^team_fenced_file()/,/^}/p" "$1" | grep -qE "\.tmp\.|mv |>\"\\\$dst\""' _ "$REPO/bin/team-lib.sh"
check "team-lib: team_fenced_file places through team_place_file" bash -c \
  'sed -n "/^team_fenced_file()/,/^}/p" "$1" | grep -q team_place_file' _ "$REPO/bin/team-lib.sh"
check "the reap watcher does not read the result path with jq directly" bash -c \
  '! sed -n "/^REAP_WATCHER=/,/^fail \"reap kick gave up/p" "$1" | grep -qE "jq [^|]*\"\\\$res\""' _ "$DISPATCH"

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
