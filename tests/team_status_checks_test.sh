#!/bin/bash
# shellcheck disable=SC2016 # fake scripts, bash -c scripts and match text hold literal dollar signs and backticks
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATUS="$REPO/bin/team-status"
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
export HOME="$TMP/home" TEAM_CONFIG_DIR="$TMP/cfg" TEAM_STATE_DIR="$TMP/state" FAKE_INVOKED="$TMP/invoked"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME" "$TMP/fakes" "$TEAM_STATE_DIR/runs"
for tool in gh claude; do
  printf '#!/bin/bash\necho "${0##*/} $*" >>"$FAKE_INVOKED"\nexit 99\n' >"$TMP/fakes/$tool"
  chmod +x "$TMP/fakes/$tool"
done
export PATH="$TMP/fakes:$PATH"

RUNS="$TEAM_STATE_DIR/runs"
rec() { printf '%s\n' "$2" >"$RUNS/$1.json"; }
OUT="" RC=0
run() {
  RC=0
  OUT="$("$STATUS" "$@" 2>"$TMP/err")" || RC=$?
}
line_of() { printf '%s\n' "$OUT" | grep -F -- "$1" | head -n 1; }

NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
rec o__app__1 "{\"repo\":\"o/app\",\"issue\":1,\"status\":\"blocked\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"reason\":\"denied: Bash(pnpm test:*)\",\"pr\":\"\",\"denials\":[{\"tool\":\"Bash\",\"detail\":\"pnpm test --filter api\"},{\"tool\":\"Write\",\"detail\":\"/x/y\"}]}"
rec o__app__2 "{\"repo\":\"o/app\",\"issue\":2,\"status\":\"pr\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"reason\":\"\",\"pr\":\"https://github.com/o/app/pull/9\"}"

echo "-- denials"
run
check "exits 0" eq "$RC" 0
check "the run line carries denied=2" has "$(line_of 'blocked')" 'denied=2'
check "the plain run line is unchanged" eq "$(line_of 'o/app#2' | sed -E 's/ +/ /g; s/ [0-9]+[smhd] / AGE /')" 'pr o/app#2 runs=1 AGE https://github.com/o/app/pull/9'
check "a denied line lists both calls" has "$OUT" 'denied  o/app#1  Bash: pnpm test --filter api; Write: /x/y'
check "no denied line for the plain run" eq "$(printf '%s\n' "$OUT" | grep -c '^denied  o/app#2' || true)" 0
check "neither gh nor claude was called" test ! -e "$FAKE_INVOKED"
run --json
check "--json carries the denials" eq "$(jq -c '[.[] | select(.issue == 1) | .denials | length]' <<<"$OUT")" '[2]'
check "--json prints no denied line" lacks "$OUT" 'denied  '
for n in 3 4 5 6 7 8; do
  rec "o__app__$n" "{\"repo\":\"o/app\",\"issue\":$n,\"status\":\"failed\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"reason\":\"x\",\"pr\":\"\",\"denials\":[{\"tool\":\"Bash\",\"detail\":\"cmd$n\"}]}"
done
run
check "at most five denied lines" eq "$(printf '%s\n' "$OUT" | grep -c '^denied  ')" 5
rec o__app__9 "{\"repo\":\"o/app\",\"issue\":9,\"status\":\"failed\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"reason\":\"x\",\"pr\":\"\",\"denials\":[{\"tool\":\"Bash\",\"detail\":\"a\\u0001b\"}]}"
run
check "control characters in a detail are cleaned" has "$OUT" 'denied  o/app#9  Bash: a b'
rec o__app__9 '{"repo":"o/app","issue":9,"status":"failed","runs":1,"denials":"nope"}'
run
check "a denials field that is not a list shows nothing" lacks "$(line_of 'o/app#9')" 'denied='

echo "-- checks"
rec o__app__10 "{\"repo\":\"o/app\",\"issue\":10,\"status\":\"pr\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"pr\":\"https://github.com/o/app/pull/10\",\"checks\":{\"status\":\"passed\",\"results\":[{\"name\":\"test\",\"status\":\"pass\",\"exit\":0}]}}"
rec o__app__11 "{\"repo\":\"o/app\",\"issue\":11,\"status\":\"blocked\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"reason\":\"proof gate failed: test\",\"pr\":\"https://github.com/o/app/pull/11\",\"checks\":{\"status\":\"failed\",\"results\":[{\"name\":\"test\",\"status\":\"fail\",\"exit\":1}]}}"
rec o__app__12 "{\"repo\":\"o/app\",\"issue\":12,\"status\":\"pr\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"pr\":\"https://github.com/o/app/pull/12\",\"checks\":{\"status\":\"skipped\",\"reason\":\"no commits ahead of the default branch\"}}"
rec o__app__13 "{\"repo\":\"o/app\",\"issue\":13,\"status\":\"pr\",\"runs\":1,\"started\":\"$NOW\",\"ended\":\"$NOW\",\"pr\":\"https://github.com/o/app/pull/13\",\"checks\":\"junk\"}"
run --all
check "a passed gate shows checks=passed" has "$(line_of 'o/app#10')" 'runs=1 checks=passed'
check "a failed gate shows checks=failed with the reason" has "$(line_of 'o/app#11')" 'runs=1 checks=failed'
check "the failed line keeps the gate reason" has "$(line_of 'o/app#11')" 'proof gate failed: test'
check "a skipped gate shows checks=skipped" has "$(line_of 'o/app#12')" 'checks=skipped'
check "a checks field that is not an object shows nothing" lacks "$(line_of 'o/app#13')" 'checks='
check "a run with no gate record has no checks column" lacks "$(line_of 'o/app#2')" 'checks='
run --json
check "--json carries the checks" eq "$(jq -c '[.[] | select(.issue == 11) | .checks.status]' <<<"$OUT")" '["failed"]'
check "no gh or claude call for checks" test ! -e "$FAKE_INVOKED"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
