#!/bin/bash
# The hook suites that the test_isolation*_test.sh shards run under an empty HOME, one tests/<name>_test.sh per line.
#   (none)         every covered suite
#   --timed        covered suites with a wall-clock budget ("want under"); a shard runs them alone, after its batch
#   --untimed      the other covered suites
#   --shards       the isolation shards themselves, as file names
#   --shard-count  how many shards there are
# run-all.sh reads this to run a covered suite once, inside the shards, instead of twice.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
SHARDS=3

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

shards() {
  local k
  echo test_isolation_test.sh
  for ((k = 2; k <= SHARDS; k++)); do echo "test_isolation_${k}_test.sh"; done
}

case "${1:-}" in
  '') covered ;;
  --timed) timed ;;
  --untimed) untimed ;;
  --shards) shards ;;
  --shard-count) echo "$SHARDS" ;;
  *)
    echo "usage: isolation-suites.sh [--timed|--untimed|--shards|--shard-count]" >&2
    exit 2
    ;;
esac
