#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
PLAN_403='Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)'
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
claims() { grep -c 'issue edit 1 .*--add-label claimed:eng' "$FAKE/gh/calls.log" || true; }
plan_repo() { printf '%s' "$PLAN_403" >"$FAKE/gh/protection/o__app.rules_fail"; }

echo "-- a private repo on a plan without branch protection is skipped before the claim"
fx_new_env
plan_repo
tick --once o/app#1
check "the issue is still ready" eq "$(labels_of)" ready
check "claimed:eng was never added" eq "$(claims)" 0
check "no run record" test ! -e "$TEAM_STATE_DIR/runs/$KEY.json"
check "no engineer started" eq "$(nclaude)" 0
check "the skip names the repo" has "$ERR" 'o/app'
check "the skip says the repo is private on a plan without branch protection" has "$ERR" 'private on a plan without branch protection'
check "the skip says what the owner can do" has "$ERR" 'make it public, upgrade the plan or remove it from scope'
check "the skip does not count as a failure" eq "$RC" 0
tick --once o/app#1
check "the next tick skips it again, still ready" eq "$(labels_of)" ready

echo "-- a dry run reports the same skip"
fx_new_env
plan_repo
tick --dry-run --once o/app#1
check "no would claim line" bash -c '[[ "$1" != *"would claim"* ]]' _ "$OUT"
check "the dry run names the plan" has "$ERR" 'private on a plan without branch protection'

echo "-- a plan limit on the classic protection read is skipped before the claim"
fx_new_env
fx_protection rules '[]'
printf '%s' "$PLAN_403" >"$FAKE/gh/protection/o__app.classic_fail"
tick --once o/app#1
check "the issue is still ready" eq "$(labels_of)" ready
check "claimed:eng was never added" eq "$(claims)" 0
check "the skip says the repo is private on a plan without branch protection" has "$ERR" 'private on a plan without branch protection'

echo "-- a protected repo dispatches as before"
fx_new_env
fx_run
check "the engineer started" eq "$(nclaude)" 1
check "the issue was claimed" eq "$(claims)" 1
check "the run did not fail" bash -c '[ "$1" != failed ]' _ "$(rec $KEY '.status')"

echo "-- a resume that meets the plan limit fails with the plain reason"
fx_new_env
export FAKE_CLAUDE_MODE=handoff FAKE_ENGINEER_CMD="printf '%s' '$PLAN_403' >\"\$FAKE/gh/protection/o__app.rules_fail\""
fx_run
unset FAKE_CLAUDE_MODE FAKE_ENGINEER_CMD
check "the first engineer started" eq "$(nclaude)" 1
check "the resume failed" eq "$(rec $KEY '.status')" failed
check "the reason says the repo is private on a plan without branch protection" has "$(rec $KEY '.reason')" 'private on a plan without branch protection'
check "the engineer was not started again" eq "$(nclaude)" 1

echo "-- other protection failures keep their path"
fx_new_env
: >"$FAKE/gh/protection/o__app.rules_fail"
fx_run
check "an API error still fails the run" eq "$(rec $KEY '.status')" failed
check "the reason keeps its wording" has "$(rec $KEY '.reason')" 'cannot verify the protection of the default branch main of o/app'
fx_new_env
fx_protection rules '[]'
fx_run
check "an unprotected branch still fails the run" eq "$(rec $KEY '.status')" failed
check "the unprotected reason is unchanged" has "$(rec $KEY '.reason')" 'default branch main of o/app is not protected'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
