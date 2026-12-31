#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
TEST_TIMEOUT="${TEST_TIMEOUT:-300}"
SUITE_DIR="${SUITE_DIR:-tests}"
if [ -z "${SUITE_SECONDS:-}" ]; then
  SUITE_SECONDS="$REPO/tests/suite-seconds.$(uname -s).txt"
  [ -f "$SUITE_SECONDS" ] || SUITE_SECONDS="$REPO/tests/suite-seconds.txt"
fi
DEFAULT_SECONDS=5
OUTER_TMP="${TMPDIR:-/tmp}"
WORK_DIR="$(mktemp -d "${OUTER_TMP%/}/t.XXXXXX")"
case "$OUTER_TMP" in */) SUITE_TMP="$WORK_DIR/" ;; *) SUITE_TMP="$WORK_DIR" ;; esac
SLOTS_ON=0
trap 'release_all_slots; rm -rf "$WORK_DIR"' EXIT

kill_tree() {
  local c
  for c in $(ps -A -o pid=,ppid= | awk -v p="$1" '$2 == p { print $1 }'); do kill_tree "$c"; done
  kill -TERM "$1" 2>/dev/null || true
}

abort_run() {
  local p
  for p in $(jobs -p); do kill_tree "$p"; done
  wait 2>/dev/null || true
  exit "$1"
}
trap 'abort_run 130' INT
trap 'abort_run 143' TERM
export CLAUDE_GUARD_LOG="$WORK_DIR/guard-log.jsonl"

# macOS mktemp with no template ignores TMPDIR and uses _CS_DARWIN_USER_TEMP_DIR (https://ss64.com/mac/mktemp.html).
mktemp() {
  local a base real=mktemp
  type -P mktemp >/dev/null || real=/usr/bin/mktemp
  for a in "$@"; do
    case "$a" in
      -d|-u|-q) ;;
      *) command "$real" "$@"; return ;;
    esac
  done
  base="${TMPDIR:-/tmp}"
  command "$real" "$@" "${base%/}/tmp.XXXXXXXXXX"
}

# An exported function, not a `#!` wrapper: each exec of a `#!` script by path leaks wired kernel memory on macOS 15/26 (https://github.com/anthropics/claude-code/issues/66020).
install_mktemp_shim() {
  if [ "$(uname -s)" != Darwin ] && [ -z "${DNW_FORCE_MKTEMP_SHIM:-}" ]; then
    unset -f mktemp
    return 0
  fi
  export -f mktemp
}
install_mktemp_shim

EXTRA=(
  "wanderlog|python3|0|claude/skills/wanderlog|python3 -m unittest -q test_wl"
  "backlog|uvx|0|claude/skills/backlog|uvx pytest -q test_generate.py -p no:cacheprovider"
  "tighten-preflight|bash|1|.|bash claude/skills/tighten/tests/preflight_test.sh"
  "tighten-tier|bash|1|.|bash claude/skills/tighten/tests/tier_test.sh"
)

ONLY="*"
GLOBS=("*")
LIST=0
PART_INDEX=""
PART_COUNT=""
PART_NAMES=""
CHECK_PARTS=""
NAMES=()
FAILED=0
COVERED=""

default_jobs() {
  local n
  n="$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
  case "$n" in ''|*[!0-9]*) n="$(sysctl -n hw.ncpu 2>/dev/null || true)" ;; esac
  case "$n" in ''|*[!0-9]*|0) n=4 ;; esac
  echo "$n"
}

timeout_cmd() {
  if command -v gtimeout >/dev/null 2>&1; then echo gtimeout
  elif command -v timeout >/dev/null 2>&1; then echo timeout
  fi
}

usage() {
  cat <<'USAGE'
Usage: tests/run-all.sh [--list] [--only <glob>[,<glob>...]] [--part <i>/<n>] [--check-parts <n>]
Runs every tests/*_test.sh plus the skill suites listed in EXTRA. TEST_TIMEOUT seconds each (default 300).
--only runs the suites whose name matches any glob; it exits 2 when none does.
JOBS=<n> runs up to n suites at once (default: core count); JOBS=1 runs them serially with live output.
DNW_HOST_SLOTS=<n> caps the suites running at once across every run-all.sh on the host (default: half the cores, 0 turns it off; ignored when GITHUB_ACTIONS is set).
SUITE_DIR=<dir> runs the *_test.sh files in another directory and skips the skill suites.
Suites launch longest first by recorded seconds (ties by name), then the skill suites.
--part <i>/<n> runs part i of n: suites are dealt out longest first, each to the part with the least recorded
  time so far, from the seconds in tests/suite-seconds.$(uname -s).txt when that file exists, else
  tests/suite-seconds.txt (SUITE_SECONDS=<file> to use another; a suite with no entry counts 5). With --list it
  prints that part.
--check-parts <n> exits 1 unless the n parts are together exactly the --list set, each suite in one part, none empty.
USAGE
}

positive_int() {
  case "$1" in ''|*[!0-9]*|0*) return 1 ;; esac
}

parse_part() {
  if ! [[ "$1" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]]; then
    echo "--part needs <i>/<n> with 1 <= i <= n, got: $1" >&2
    exit 2
  fi
  PART_INDEX="${BASH_REMATCH[1]}"
  PART_COUNT="${BASH_REMATCH[2]}"
  if [ "$PART_INDEX" -gt "$PART_COUNT" ]; then
    echo "--part needs <i>/<n> with 1 <= i <= n, got: $1" >&2
    exit 2
  fi
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help) usage; exit 0 ;;
      --list) LIST=1 ;;
      --only)
        [ $# -ge 2 ] || { echo "--only needs a glob" >&2; exit 2; }
        ONLY="$2"
        IFS=, read -r -a GLOBS <<<"$ONLY"
        shift
        ;;
      --part)
        [ $# -ge 2 ] || { echo "--part needs <i>/<n>" >&2; exit 2; }
        parse_part "$2"
        shift
        ;;
      --check-parts)
        [ $# -ge 2 ] || { echo "--check-parts needs a count" >&2; exit 2; }
        positive_int "$2" || { echo "--check-parts needs a positive integer, got: $2" >&2; exit 2; }
        CHECK_PARTS="$2"
        shift
        ;;
      *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
  done
}

matches_only() {
  local g
  for g in ${GLOBS[@]+"${GLOBS[@]}"}; do
    # shellcheck disable=SC2254 # $g is an intended glob
    case "$1" in $g) return 0 ;; esac
  done
  return 1
}

list_names() {
  local f e
  for f in "$SUITE_DIR"/*_test.sh; do
    basename "$f"
  done | LC_ALL=C sort
  if [ "$SUITE_DIR" != tests ]; then return 0; fi
  for e in "${EXTRA[@]}"; do
    echo "${e%%|*}"
  done
}

ordered_suites() {
  local f tab
  tab="$(printf '\t')"
  for f in "$SUITE_DIR"/*_test.sh; do
    basename "$f"
  done | weigh | LC_ALL=C sort -t "$tab" -k1,1nr -k2,2 | while IFS="$tab" read -r _ f; do
    echo "$SUITE_DIR/$f"
  done
}

weigh() {
  awk -F '\t' -v def="$DEFAULT_SECONDS" -v wf="$SUITE_SECONDS" '
    BEGIN {
      while ((getline line < wf) > 0) {
        if (split(line, f, " ") >= 2 && f[1] !~ /^#/ && f[2] ~ /^[0-9]+$/) w[f[1]] = f[2]
      }
    }
    { printf "%d\t%s\n", ($0 in w) ? w[$0] : def, $0 }'
}

assign_parts() {
  local tab
  tab="$(printf '\t')"
  list_names | weigh | LC_ALL=C sort -t "$tab" -k1,1nr -k2,2 | awk -F '\t' -v n="$1" '
    BEGIN { for (i = 1; i <= n; i++) load[i] = 0 }
    {
      best = 1
      for (i = 2; i <= n; i++) if (load[i] < load[best]) best = i
      load[best] += $1
      printf "%d\t%s\n", best, $2
    }'
}

part_names() {
  assign_parts "$2" | awk -F '\t' -v i="$1" '$1 == i { print $2 }'
}

only_matches_some() {
  local n
  for n in $(list_names); do
    if matches_only "$n"; then return 0; fi
  done
  return 1
}

in_part() {
  [ -z "$PART_COUNT" ] && return 0
  case "$PART_NAMES" in *"
$1
"*) return 0 ;; esac
  return 1
}

check_parts() {
  local n="$1" i names count secs all union problems=0
  local seen=""
  all="$(list_names | LC_ALL=C sort)"
  for ((i = 1; i <= n; i++)); do
    names="$(part_names "$i" "$n")"
    count="$(printf '%s\n' "$names" | grep -c . || true)"
    secs="$(printf '%s\n' "$names" | grep . | weigh | awk -F '\t' '{ s += $1 } END { print s + 0 }' || true)"
    echo "part $i/$n: $count suites, ${secs:-0} s recorded"
    if [ "$count" -eq 0 ]; then
      echo "part $i/$n is empty" >&2
      problems=1
    fi
    seen="$seen$names"$'\n'
  done
  union="$(printf '%s' "$seen" | grep . | LC_ALL=C sort || true)"
  problems=$((problems + $(report_diff "missing from every part" "$(LC_ALL=C comm -23 <(printf '%s\n' "$all") <(printf '%s\n' "$union"))")))
  problems=$((problems + $(report_diff "in more than one part" "$(printf '%s\n' "$union" | uniq -d)")))
  problems=$((problems + $(report_diff "not a suite" "$(LC_ALL=C comm -13 <(printf '%s\n' "$all") <(printf '%s\n' "$union" | uniq))")))
  [ "$problems" -eq 0 ]
}

report_diff() {
  local label="$1" list="$2" name found=0
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    echo "$label: $name" >&2
    found=1
  done <<<"$list"
  echo "$found"
}

run_suite() {
  local idx="$1" name="$2" dir="$3"
  shift 3
  local tmo start secs rc=0 result=pass
  tmo="$(timeout_cmd)"
  echo "== $name"
  start=$(date +%s)
  if [ -n "$tmo" ]; then
    (export TMPDIR="$SUITE_TMP"; cd "$dir" && "$tmo" "$TEST_TIMEOUT" "$@" </dev/null) || rc=$?
  else
    (export TMPDIR="$SUITE_TMP"; cd "$dir" && "$@" </dev/null) || rc=$?
  fi
  secs=$(($(date +%s) - start))
  if [ "$secs" -lt 0 ]; then secs=0; fi
  if [ "$rc" -eq 124 ]; then echo "timeout after ${TEST_TIMEOUT}s"; fi
  if [ "$rc" -ne 0 ]; then result=FAIL; fi
  echo "$result|$secs" >"$WORK_DIR/$idx.res"
}

skip_suite() {
  echo "== $1"
  echo "$3"
  echo "skip|0" >"$WORK_DIR/$2.res"
}

find_covered() {
  local f s
  COVERED=""
  [ -f "$SUITE_DIR/isolation-suites.sh" ] || return 0
  for s in $(bash "$SUITE_DIR/isolation-suites.sh" --shards); do
    [ -f "$SUITE_DIR/$s" ] || return 0
    matches_only "$s" || return 0
  done
  for f in $(bash "$SUITE_DIR/isolation-suites.sh"); do
    COVERED="$COVERED $(basename "$f") "
  done
}

mark_covered() {
  local idx="$1" name="$2"
  if [ "$JOBS" -le 1 ]; then
    echo "== $name"
    echo "covered: runs inside the test_isolation suites"
  fi
  echo "covered|0" >"$WORK_DIR/$idx.res"
}

slots_init() {
  SLOTS_ON=0
  if [ -n "${GITHUB_ACTIONS:-}" ] || [ -n "${DNW_SLOTS_HELD:-}" ]; then return 0; fi
  SLOTS="${DNW_HOST_SLOTS:-$(($(default_jobs) / 2))}"
  case "$SLOTS" in ''|*[!0-9]*) echo "DNW_HOST_SLOTS must be a non-negative integer" >&2; exit 2 ;; esac
  if [ "$SLOTS" -eq 0 ]; then return 0; fi
  SLOTS_DIR="${DNW_SLOTS_DIR:-${XDG_RUNTIME_DIR:-$HOME/.cache/do-no-work}/test-slots}"
  mkdir -p "$SLOTS_DIR"
  SLOTS_ON=1
  export DNW_SLOTS_HELD=1
}

pid_alive() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$1" 2>/dev/null
}

slot_reclaim() {
  local k="$1" dead="$2" guard="$SLOTS_DIR/reclaim" cur
  if ! ln -s "$$" "$guard" 2>/dev/null; then
    cur="$(readlink "$guard" 2>/dev/null || true)"
    if [ -n "$cur" ] && ! pid_alive "$cur"; then rm -f "$guard"; fi
    return 0
  fi
  cur="$(readlink "$SLOTS_DIR/slot.$k" 2>/dev/null || true)"
  if [ -n "$dead" ] && [ "$cur" = "$dead" ]; then rm -f "$SLOTS_DIR/slot.$k"; fi
  rm -f "$guard"
}

slot_try() {
  local k="$1" owner
  if ln -s "$$" "$SLOTS_DIR/slot.$k" 2>/dev/null; then return 0; fi
  owner="$(readlink "$SLOTS_DIR/slot.$k" 2>/dev/null || true)"
  if [ -n "$owner" ] && ! pid_alive "$owner"; then slot_reclaim "$k" "$owner"; fi
  return 1
}

acquire_slot() {
  SLOT=""
  if [ "$SLOTS_ON" -ne 1 ]; then return 0; fi
  local k
  while :; do
    k=1
    while [ "$k" -le "$SLOTS" ]; do
      if slot_try "$k"; then SLOT="$k"; return 0; fi
      k=$((k + 1))
    done
    sleep 0.2
  done
}

release_slot() {
  if [ -n "$1" ]; then rm -f "$SLOTS_DIR/slot.$1"; fi
}

release_all_slots() {
  local l
  if [ "${SLOTS_ON:-0}" -ne 1 ]; then return 0; fi
  for l in "$SLOTS_DIR"/slot.*; do
    if [ "$(readlink "$l" 2>/dev/null || true)" = "$$" ]; then rm -f "$l"; fi
  done
}

launch() {
  local idx="$1" rc
  shift
  if [ "$JOBS" -le 1 ]; then
    acquire_slot
    rc=0
    "$@" || rc=$?
    release_slot "$SLOT"
    return "$rc"
  fi
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do
    sleep 0.2
  done
  acquire_slot
  (
    rc=0
    "$@" >"$WORK_DIR/$idx.log" 2>&1 || rc=$?
    release_slot "$SLOT"
    exit "$rc"
  ) &
}

launch_extra() {
  local idx="$1" name tool linux dir cmd words
  IFS='|' read -r name tool linux dir cmd <<<"$2"
  matches_only "$name" || return 0
  in_part "$name" || return 0
  NAMES+=("$name")
  if [ "$linux" = 1 ] && [ "$(uname -s)" != Linux ]; then
    launch "$idx" skip_suite "$name" "$idx" "skip (non-Linux)"
    return 0
  fi
  if ! command -v "$tool" >/dev/null 2>&1; then
    launch "$idx" skip_suite "$name" "$idx" "skip (tool missing: $tool)"
    return 0
  fi
  read -r -a words <<<"$cmd"
  launch "$idx" run_suite "$idx" "$name" "$REPO/$dir" "${words[@]}"
}

result_of() {
  local r
  r="$(cat "$WORK_DIR/$1.res")"
  echo "${r%%|*}"
}

summary() {
  local i r
  echo
  printf '%-34s %-6s %s\n' name result seconds
  for i in "${!NAMES[@]}"; do
    r="$(cat "$WORK_DIR/$i.res")"
    printf '%-34s %-6s %s\n' "${NAMES[$i]}" "${r%%|*}" "${r##*|}"
    if [ "${r%%|*}" = FAIL ]; then FAILED=1; fi
  done
}

print_failed_logs() {
  local i
  for i in "${!NAMES[@]}"; do
    if [ "$(result_of "$i")" = FAIL ]; then
      echo
      echo "---- log: ${NAMES[$i]}"
      cat "$WORK_DIR/$i.log"
    fi
  done
}

build_stub_shim() {
  if [ -x "${STUB_SHIM_BIN:-}" ]; then return 0; fi
  if (. "$REPO/tests/stub_lib.sh" && stub_build_shim "$WORK_DIR/stub-shim"); then
    export STUB_SHIM_BIN="$WORK_DIR/stub-shim"
  fi
}

main() {
  parse_args "$@"
  if [ -n "$CHECK_PARTS" ]; then
    check_parts "$CHECK_PARTS"
    return
  fi
  if [ "$LIST" = 1 ]; then
    if [ -n "$PART_COUNT" ]; then part_names "$PART_INDEX" "$PART_COUNT"; else list_names; fi
    return 0
  fi
  JOBS="${JOBS:-$(default_jobs)}"
  case "$JOBS" in ''|*[!0-9]*|0) echo "JOBS must be a positive integer" >&2; exit 2 ;; esac
  local f name e idx=0
  if [ -n "$PART_COUNT" ]; then
    PART_NAMES=$'\n'"$(part_names "$PART_INDEX" "$PART_COUNT")"$'\n'
    echo "part $PART_INDEX/$PART_COUNT: $(printf '%s' "$PART_NAMES" | grep -c . || true) suites"
  fi
  build_stub_shim
  slots_init
  find_covered
  for f in $(ordered_suites); do
    name="$(basename "$f")"
    matches_only "$name" || continue
    in_part "$name" || continue
    NAMES+=("$name")
    case "$COVERED" in
      *" $name "*) mark_covered "$idx" "$name" ;;
      *) launch "$idx" run_suite "$idx" "$name" "$REPO" bash "$f" ;;
    esac
    idx=$((idx + 1))
  done
  if [ "$SUITE_DIR" = tests ]; then
    for e in "${EXTRA[@]}"; do
      launch_extra "$idx" "$e"
      if [ "${#NAMES[@]}" -gt "$idx" ]; then idx=$((idx + 1)); fi
    done
  fi
  if [ "${#NAMES[@]}" -eq 0 ]; then
    if [ -n "$PART_COUNT" ] && only_matches_some; then
      echo "part $PART_INDEX/$PART_COUNT holds no suite that matches --only $ONLY"
      return 0
    fi
    echo "no suite matches --only $ONLY"
    exit 2
  fi
  wait
  summary
  if [ "$FAILED" = 1 ] && [ "$JOBS" -gt 1 ]; then print_failed_logs; fi
  return "$FAILED"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
