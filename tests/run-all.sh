#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
TEST_TIMEOUT="${TEST_TIMEOUT:-300}"
SUITE_DIR="${SUITE_DIR:-tests}"
WORK_DIR="$(mktemp -d)"
SLOTS_ON=0
trap 'release_all_slots; rm -rf "$WORK_DIR"' EXIT
export CLAUDE_GUARD_LOG="$WORK_DIR/guard-log.jsonl"

EXTRA=(
  "wanderlog|python3|0|claude/skills/wanderlog|python3 -m unittest -q test_wl"
  "backlog|uvx|0|claude/skills/backlog|uvx pytest -q test_generate.py -p no:cacheprovider"
  "tighten-preflight|bash|1|.|bash claude/skills/tighten/tests/preflight_test.sh"
  "tighten-tier|bash|1|.|bash claude/skills/tighten/tests/tier_test.sh"
)

SLOWEST_FIRST=(
  test_isolation_test.sh
  test_isolation_2_test.sh
  test_isolation_3_test.sh
  team_dispatch_handoff_test.sh
  team_dispatch_answer_test.sh
  team_dispatch_finalise_test.sh
  team_dispatch_test.sh
  team_dispatch_question_test.sh
  team_dispatch_review_test.sh
  team_roles_test.sh
  review_eval_adversarial_test.sh
  team_chief_answer_test.sh
  team_security_test.sh
)

ONLY="*"
GLOBS=("*")
LIST=0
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
Usage: tests/run-all.sh [--list] [--only <glob>[,<glob>...]]
Runs every tests/*_test.sh plus the skill suites listed in EXTRA. TEST_TIMEOUT seconds each (default 300).
--only runs the suites whose name matches any glob; it exits 2 when none does.
JOBS=<n> runs up to n suites at once (default: core count); JOBS=1 runs them serially with live output.
DNW_HOST_SLOTS=<n> caps the suites running at once across every run-all.sh on the host (default: half the cores, 0 turns it off; ignored when GITHUB_ACTIONS is set).
SUITE_DIR=<dir> runs the *_test.sh files in another directory and skips the skill suites.
USAGE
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
  local n f
  for n in "${SLOWEST_FIRST[@]}"; do
    if [ -f "$SUITE_DIR/$n" ]; then echo "$SUITE_DIR/$n"; fi
  done
  for f in "$SUITE_DIR"/*_test.sh; do
    for n in "${SLOWEST_FIRST[@]}"; do
      if [ "$(basename "$f")" = "$n" ]; then continue 2; fi
    done
    echo "$f"
  done
}

run_suite() {
  local idx="$1" name="$2" dir="$3"
  shift 3
  local tmo start secs rc=0 result=pass
  tmo="$(timeout_cmd)"
  echo "== $name"
  start=$(date +%s)
  if [ -n "$tmo" ]; then
    (cd "$dir" && "$tmo" "$TEST_TIMEOUT" "$@" </dev/null) || rc=$?
  else
    (cd "$dir" && "$@" </dev/null) || rc=$?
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
    if ! pid_alive "$cur"; then rm -f "$guard"; fi
    return 0
  fi
  cur="$(readlink "$SLOTS_DIR/slot.$k" 2>/dev/null || true)"
  if [ "$cur" = "$dead" ]; then rm -f "$SLOTS_DIR/slot.$k"; fi
  rm -f "$guard"
}

slot_try() {
  local k="$1" owner
  if ln -s "$$" "$SLOTS_DIR/slot.$k" 2>/dev/null; then return 0; fi
  owner="$(readlink "$SLOTS_DIR/slot.$k" 2>/dev/null || true)"
  if ! pid_alive "$owner"; then slot_reclaim "$k" "$owner"; fi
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

main() {
  parse_args "$@"
  if [ "$LIST" = 1 ]; then
    list_names
    return 0
  fi
  JOBS="${JOBS:-$(default_jobs)}"
  case "$JOBS" in ''|*[!0-9]*|0) echo "JOBS must be a positive integer" >&2; exit 2 ;; esac
  local f name e idx=0
  slots_init
  find_covered
  for f in $(ordered_suites); do
    name="$(basename "$f")"
    matches_only "$name" || continue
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
    echo "no suite matches --only $ONLY"
    exit 2
  fi
  wait
  summary
  if [ "$FAILED" = 1 ] && [ "$JOBS" -gt 1 ]; then print_failed_logs; fi
  return "$FAILED"
}

main "$@"
