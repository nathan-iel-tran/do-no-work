#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

PLAN_403='Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)'
nskips() { printf '%s\n' "$ERR" | grep -c 'private on a plan without branch protection' || true; }

echo "-- a private repo on a plan without branch protection: one read and one skip per tick"
new_env
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
printf '%s' "$PLAN_403" >"$FAKE/gh/rules_fail"
tick
check "the rules were read once for two issues" eq "$(ncalls 'api repos/o/app/rules/branches/main')" 1
check "one skip line" eq "$(nskips)" 1
check "no claim" eq "$(ncalls 'issue edit')" 0
check "no engineer" eq "$(nclaude eng)" 0
check "no run record" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"

echo "-- a dry run reads once and reports the skip once"
new_env
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
printf '%s' "$PLAN_403" >"$FAKE/gh/rules_fail"
tick --dry-run
check "the rules were read once" eq "$(ncalls 'api repos/o/app/rules/branches/main')" 1
check "one skip line" eq "$(nskips)" 1
check "no would claim line" bash -c '[[ "$1" != *"would claim"* ]]' _ "$OUT"

echo "-- a protected repo is read once for two issues"
new_env
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
tick --dry-run
check "the rules were read once" eq "$(ncalls 'api repos/o/app/rules/branches/main')" 1
check "both would be claimed" eq "$(printf '%s\n' "$OUT" | grep -c 'would claim')" 2

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
