#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
. "$REPO/tests/stub_lib.sh"
fx_init

KEY=o__app__1
PLAN_403='Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)'
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
claims() { grep -c 'issue edit 1 .*--add-label claimed:eng' "$FAKE/gh/calls.log" || true; }
lander_calls() { if [ -f "$FAKE/lander.calls" ]; then grep -c . "$FAKE/lander.calls"; else echo 0; fi; }
plan_rules() { printf '%s' "$PLAN_403" >"$FAKE/gh/protection/o__app.rules_fail"; }
plan_classic() {
  fx_protection rules '[]'
  printf '%s' "$PLAN_403" >"$FAKE/gh/protection/o__app.classic_fail"
}
fake_lander() {
  stub_install "$T/bin" team-lander <<EOF
printf '%s\n' "\$*" >>"$FAKE/lander.calls"
[ "$1" = 0 ] || echo "$2" >&2
exit $1
EOF
}

echo "-- the lander covers a repo whose protection GitHub cannot show"
fx_new_env
plan_rules
fake_lander 0 ""
fx_run
check "the engineer started" eq "$(nclaude)" 1
check "the issue was claimed" eq "$(claims)" 1
check "the run did not fail" bash -c '[ "$1" != failed ]' _ "$(rec $KEY '.status')"
check "the lander was asked about the repo" has "$(cat "$FAKE/lander.calls")" '--covers o/app'

echo "-- the classic protection read hits the plan limit"
fx_new_env
plan_classic
fake_lander 0 ""
fx_run
check "the engineer started" eq "$(nclaude)" 1

echo "-- the lander does not cover it: the plan-limit skip stays"
fx_new_env
plan_rules
fake_lander 1 "o/app is archived or lacks the topic claude-team"
tick --once o/app#1
check "the issue is still ready" eq "$(labels_of)" ready
check "claimed:eng was never added" eq "$(claims)" 0
check "no engineer started" eq "$(nclaude)" 0
check "the skip says the repo is private on a plan without branch protection" has "$ERR" 'private on a plan without branch protection'
check "the skip keeps its advice" has "$ERR" 'make it public, upgrade the plan or remove it from scope'
check "the skip carries the lander's reason" has "$ERR" 'lacks the topic claude-team'

echo "-- no lander installed: the plan-limit skip stays"
fx_new_env
plan_rules
tick --once o/app#1
check "the issue is still ready" eq "$(labels_of)" ready
check "no engineer started" eq "$(nclaude)" 0
check "the skip says the lander is not installed" has "$ERR" 'team-lander is not installed'

echo "-- protection GitHub can answer is still required"
fx_new_env
fx_protection rules '[]'
fake_lander 0 ""
fx_run
check "an unprotected branch still fails the run" eq "$(rec $KEY '.status')" failed
check "the unprotected reason is unchanged" has "$(rec $KEY '.reason')" 'default branch main of o/app is not protected'
check "the lander was never asked" eq "$(lander_calls)" 0
fx_new_env
fake_lander 1 "no"
fx_run
check "a protected repo dispatches without the lander" eq "$(nclaude)" 1
check "a protected repo never asks the lander" eq "$(lander_calls)" 0

echo "-- another API error is not a plan limit"
fx_new_env
: >"$FAKE/gh/protection/o__app.rules_fail"
fake_lander 0 ""
fx_run
check "an API error still fails the run" eq "$(rec $KEY '.status')" failed
check "the lander was never asked" eq "$(lander_calls)" 0

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
