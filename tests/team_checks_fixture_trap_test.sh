#!/bin/bash
# shellcheck disable=SC2016 # the harness bodies are scripts for a child bash and hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"

ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

leftovers() {
  local tmpdir="$ROOT/tmp"
  rm -rf "$tmpdir"
  mkdir -p "$tmpdir"
  if ! TMPDIR="$tmpdir" REPO="$REPO" bash -c '. "$REPO/tests/team_checks_fixture.sh"; '"$1" >/dev/null 2>&1; then
    echo "child-failed"
    return 0
  fi
  find "$tmpdir" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' '
}

check "an EXIT trap set before fx_init still runs" test "$(leftovers 'LT="$(mktemp -d)"; trap "rm -rf \"\$LT\"" EXIT; fx_init')" = 0
check "fx_init alone leaves nothing behind" test "$(leftovers 'fx_init')" = 0
check "calling fx_init twice leaves nothing behind" test "$(leftovers 'LT="$(mktemp -d)"; trap "rm -rf \"\$LT\"" EXIT; fx_init; fx_init')" = 0
check "a trap set after fx_init that also removes TMP leaves nothing behind" test "$(leftovers 'fx_init; trap "rm -rf \"\$TMP\"" EXIT')" = 0
HASH="$(printf '\043')"
export HASH
check "an earlier trap ending in a comment does not swallow the fx_init cleanup" test "$(leftovers 'LT="$(mktemp -d)"; trap "rm -rf \"\$LT\" $HASH done" EXIT; fx_init')" = 0
check "a crashing child fails the leftovers check" test "$(leftovers 'fx_init; exit 3')" = child-failed

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
