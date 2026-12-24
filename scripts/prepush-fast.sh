#!/bin/bash
# Fast static checks before a push: the suites that have turned CI red for seconds-long reasons.
# Run by the pre-push hook in .pre-commit-config.yaml. No network, no gh.
# It checks the working checkout (staged and untracked files included), not the ref being pushed.
# An interrupt removes the temp dir but does not stop a step already running; each ends within seconds.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

SUITES="portability docs_links help_flags review_pin_bump ci_workflow"
WORK=""

cleanup() {
  [ -z "$WORK" ] || rm -rf "$WORK"
}
trap cleanup EXIT

step_suite() {
  local f="tests/$1_test.sh"
  [ -f "$f" ] || { echo "missing $f"; return 1; }
  bash "$f"
}

step_changelog() {
  ./scripts/changelog.sh check
}

step_syntax() {
  local f first rc=0
  for f in install.sh tests/*.sh bin/* claude/hooks/*.sh; do
    [ -f "$f" ] || continue
    first=""
    IFS= read -r first <"$f" || true
    case "$first" in *bash*) ;; *) continue ;; esac
    bash -n "$f" || { echo "syntax error in $f"; rc=1; }
  done
  return "$rc"
}

main() {
  local start name i rc=0 s
  local names=() PIDS=()
  WORK="$(mktemp -d)" || return 1
  start=$(date +%s)

  for s in $SUITES; do
    names+=("$s")
    step_suite "$s" >"$WORK/$s.log" 2>&1 &
    PIDS+=("$!")
  done
  names+=("changelog")
  step_changelog >"$WORK/changelog.log" 2>&1 &
  PIDS+=("$!")
  names+=("syntax")
  step_syntax >"$WORK/syntax.log" 2>&1 &
  PIDS+=("$!")

  for i in "${!names[@]}"; do
    name="${names[$i]}"
    if wait "${PIDS[$i]}"; then
      echo "ok   $name"
    else
      echo "FAIL $name"
      sed 's/^/     /' "$WORK/$name.log"
      rc=1
    fi
  done
  echo "prepush-fast: $(($(date +%s) - start))s"
  return "$rc"
}

main "$@"
