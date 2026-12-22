#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
SHARDS=3
TIMED_SHARD=3
HEAVY="team_hooks team_mechanic team_librarian team_knowledge apply doctor claude_review_floor team_scope stop_typecheck"

usage() {
  cat <<'USAGE'
Usage: tests/isolation-suites.sh [--timed | --untimed | --shard K | --shard-count | --timed-shard | --shards]
Prints the hook suites the test_isolation shards run under an empty HOME, one tests/<name>_test.sh per line.
  (none)         every covered suite
  --timed        covered suites with a wall-clock budget ("want under"); one shard runs them one at a time
  --untimed      the other covered suites
  --shard K      the untimed suites shard K runs (the HEAVY suites are dealt out first so the shards balance)
  --shard-count  how many shards there are
  --timed-shard  the shard that runs the timed suites
  --shards       the shard suites themselves, as file names
run-all.sh reads this so a covered suite runs once, inside the shards.
USAGE
}

covered() {
  grep -lF '/claude/hooks' tests/*_test.sh | grep -v '^tests/test_isolation' || true
}

timed() {
  local suites
  suites="$(covered)"
  if [ -z "$suites" ]; then return 0; fi
  # shellcheck disable=SC2086 # $suites is a newline list of repo-relative paths with no spaces
  grep -lF 'want under' $suites || true
}

untimed() {
  local f t
  t="
$(timed)
"
  while IFS= read -r f; do
    case "$t" in *"
$f
"*) continue ;; esac
    echo "$f"
  done < <(covered)
}

heaviest_first() {
  local f h all
  all="
$(untimed)
"
  for h in $HEAVY; do
    f="tests/${h}_test.sh"
    case "$all" in *"
$f
"*) echo "$f" ;; esac
  done
  while IFS= read -r f; do
    h="$(basename "$f" _test.sh)"
    case " $HEAVY " in *" $h "*) continue ;; esac
    echo "$f"
  done < <(untimed)
}

shard() {
  local k="$1" i=0 f
  while IFS= read -r f; do
    if [ $((i % SHARDS)) -eq $((k - 1)) ]; then echo "$f"; fi
    i=$((i + 1))
  done < <(heaviest_first)
}

shards() {
  local k
  echo test_isolation_test.sh
  for ((k = 2; k <= SHARDS; k++)); do echo "test_isolation_${k}_test.sh"; done
}

case "${1:-}" in
  '') covered ;;
  --timed) timed ;;
  --untimed) untimed ;;
  --shard)
    case "${2:-}" in '' | *[!0-9]* | 0) usage >&2; exit 2 ;; esac
    shard "$2"
    ;;
  --shard-count) echo "$SHARDS" ;;
  --timed-shard) echo "$TIMED_SHARD" ;;
  --shards) shards ;;
  -h | --help) usage ;;
  *)
    usage >&2
    exit 2
    ;;
esac
