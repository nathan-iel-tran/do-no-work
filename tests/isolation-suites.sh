#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
UNTIMED_SHARDS=5
SHARDS=6
TIMED_SHARD=6
DEFAULT_SECONDS=5
WEIGHTS="${WEIGHTS:-land:180 doctor:125 team_chief_guard:125 team_hooks:110 team_librarian:94 land_tiers:78 team_mechanic:70 apply:46 team_knowledge:38 team_chief_flags:30 merge_routes:22 claude_review_floor:22 stop_typecheck:21 team_scope:14 research_hooks:10}"

usage() {
  cat <<'USAGE'
Usage: tests/isolation-suites.sh [--timed | --untimed | --shard K | --shard-count | --timed-shard | --shards]
Prints the hook suites the test_isolation shards run under an empty HOME, one tests/<name>_test.sh per line.
  (none)         every covered suite
  --timed        covered suites with a wall-clock budget ("want under"); one shard runs them one at a time
  --untimed      the other covered suites
  --shard K      the untimed suites shard K runs (heaviest first, each to the shard with the least recorded time so far; the timed shard holds none)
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
  local f t all
  t="
$(timed)
"
  all="$(covered)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$t" in *"
$f
"*) continue ;; esac
    echo "$f"
  done <<<"$all"
}

weight_of() {
  local w
  for w in $WEIGHTS; do
    if [ "${w%%:*}" = "$1" ]; then echo "${w##*:}"; return 0; fi
  done
  echo "$DEFAULT_SECONDS"
}

heaviest_first() {
  local f h w all lines=""
  all="$(untimed)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    h="$(basename "$f" _test.sh)"
    lines="$lines$(weight_of "$h") $f
"
  done <<<"$all"
  printf '%s' "$lines" | sort -k1,1nr -k2,2 | sed 's/^[0-9]* //'
}

shard() {
  local k="$1" f w i best all
  local -a load
  all="$(heaviest_first)"
  for ((i = 1; i <= UNTIMED_SHARDS; i++)); do load[i]=0; done
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    w="$(weight_of "$(basename "$f" _test.sh)")"
    best=1
    for ((i = 2; i <= UNTIMED_SHARDS; i++)); do
      if [ "${load[i]}" -lt "${load[best]}" ]; then best=$i; fi
    done
    load[best]=$((load[best] + w))
    if [ "$best" -eq "$k" ]; then echo "$f"; fi
  done <<<"$all"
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
