#!/bin/bash
# shellcheck disable=SC2016 # JSON test inputs hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init
# shellcheck source=bin/team-lib.sh
. "$REPO/bin/team-lib.sh"

KEY=o__app__1
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
api_calls() { grep -c "^gh api repos/o/app/$1" "$FAKE/gh/calls.log" || true; }
FULL_RULES='[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request"}]'
FULL_CLASSIC='{"required_pull_request_reviews":{"required_approving_review_count":1},"enforce_admins":{"enabled":true},"allow_force_pushes":{"enabled":false},"allow_deletions":{"enabled":false}}'
missing() { team_protection_missing "$1" "$2" | paste -sd, -; }

echo "-- what protection must cover: direct pushes, force pushes and deletion"
check "rulesets with pull_request, non_fast_forward and deletion cover everything" eq "$(missing "$FULL_RULES" null)" ""
check "an update rule covers direct pushes" eq "$(missing '[{"type":"update"},{"type":"non_fast_forward"},{"type":"deletion"}]' null)" ""
check "no rules and no classic protection: all three are missing" eq "$(missing '[]' null)" "direct pushes,force pushes,deletion"
check "no deletion rule" eq "$(missing '[{"type":"pull_request"},{"type":"non_fast_forward"}]' null)" "deletion"
check "no force push rule" eq "$(missing '[{"type":"pull_request"},{"type":"deletion"}]' null)" "force pushes"
check "only unrelated rules" eq "$(missing '[{"type":"required_status_checks"},{"type":"creation"}]' null)" "direct pushes,force pushes,deletion"
check "complete classic protection covers everything" eq "$(missing '[]' "$FULL_CLASSIC")" ""
check "classic push restrictions alone do not cover direct pushes (an owner can list themselves)" eq "$(missing '[]' '{"restrictions":{"users":[]},"enforce_admins":{"enabled":true},"allow_force_pushes":{"enabled":false},"allow_deletions":{"enabled":false}}')" "direct pushes"
check "classic protection that lets administrators bypass covers nothing" eq "$(missing '[]' "$(jq -c '.enforce_admins.enabled = false' <<<"$FULL_CLASSIC")")" "direct pushes,force pushes,deletion,administrators can bypass the branch protection"
check "classic protection that allows force pushes" eq "$(missing '[]' "$(jq -c '.allow_force_pushes.enabled = true' <<<"$FULL_CLASSIC")")" "force pushes"
check "classic protection that allows deletion" eq "$(missing '[]' "$(jq -c '.allow_deletions.enabled = true' <<<"$FULL_CLASSIC")")" "deletion"
check "classic protection without required reviews or restrictions" eq "$(missing '[]' "$(jq -c 'del(.required_pull_request_reviews)' <<<"$FULL_CLASSIC")")" "direct pushes"
check "rulesets and classic protection add up" eq "$(missing '[{"type":"deletion"}]' "$(jq -c '.allow_deletions.enabled = true' <<<"$FULL_CLASSIC")")" ""
check "rules that are not an array are not trusted" eq "$(missing '{"message":"x"}' null)" "direct pushes,force pushes,deletion"

echo "-- a protected default branch dispatches"
fx_new_env
fx_run
check "the engineer started" eq "$(nclaude)" 1
check "the run did not fail" bash -c '[ "$1" != failed ]' _ "$(rec $KEY '.status')"
check "the dispatcher read the rules of the default branch at preflight and again at launch" eq "$(api_calls 'rules/branches/main')" 2
check "complete rulesets need no classic call" eq "$(api_calls 'branches/main/protection')" 0

echo "-- an unprotected default branch is refused before any engineer starts"
fx_new_env
fx_protection rules '[]'
fx_run
check "no engineer started" eq "$(nclaude)" 0
check "the run failed" eq "$(rec $KEY '.status')" failed
check "the reason says the default branch is not protected" has "$(rec $KEY '.reason')" 'default branch main of o/app is not protected'
check "the reason names the missing protections" has "$(rec $KEY '.reason')" 'direct pushes, force pushes, deletion'
check "the reason says what to add" has "$(rec $KEY '.reason')" 'ruleset or branch protection'
check "the issue needs a human" has "$(labels_of)" needs-human
check "the comment carries the reason" has "$(comments)" 'is not protected'
check "the classic API was asked at preflight and at launch" eq "$(api_calls 'branches/main/protection')" 2
check "no worktree was created" test ! -d "$(wt1)"

echo "-- rulesets that miss one protection name only that one"
fx_new_env
fx_protection rules '[{"type":"pull_request"},{"type":"non_fast_forward"}]'
fx_run
check "refused" eq "$(rec $KEY '.status')" failed
check "only deletion is named" has "$(rec $KEY '.reason')" 'missing deletion: add a ruleset'

echo "-- the API failing is not a reason to dispatch"
fx_new_env
: >"$FAKE/gh/protection/o__app.rules_fail"
fx_run
check "rules API error: no engineer" eq "$(nclaude)" 0
check "rules API error: failed" eq "$(rec $KEY '.status')" failed
check "rules API error: the reason says it could not verify" has "$(rec $KEY '.reason')" 'cannot verify the protection of the default branch main of o/app'
check "rules API error: the reason holds the API error" has "$(rec $KEY '.reason')" 'HTTP 500'
fx_new_env
fx_protection rules '[]'
: >"$FAKE/gh/protection/o__app.classic_fail"
fx_run
check "classic API error: no engineer" eq "$(nclaude)" 0
check "classic API error: failed" eq "$(rec $KEY '.status')" failed
check "classic API error: the reason holds the API error" has "$(rec $KEY '.reason')" 'HTTP 403'
fx_new_env
fx_protection rules 'not json'
fx_run
check "rules that are not JSON: no engineer" eq "$(nclaude)" 0
check "rules that are not JSON: the reason says it could not verify" has "$(rec $KEY '.reason')" 'cannot verify'

fx_new_env
fx_protection rules "$(jq -nc '[range(0; 4000) | {type: "required_status_checks", parameters: {pad: ("x" * 60)}}]')"
fx_run
check "rules over the argv limit: no engineer" eq "$(nclaude)" 0
check "rules over the argv limit: failed" eq "$(rec $KEY '.status')" failed
fx_new_env
fx_protection rules '[]'
fx_protection classic '{'
fx_run
check "classic that is not JSON: no engineer" eq "$(nclaude)" 0
check "classic that is not JSON: failed" eq "$(rec $KEY '.status')" failed
fx_new_env
fx_protection rules "$(jq -nc '[{type: "deletion"}, {type: "non_fast_forward"}, {type: "pull_request"}] + [range(0; 4000) | {type: "required_status_checks", parameters: {pad: ("x" * 60)}}]')"
fx_run
check "complete rules in a body over the argv limit: the engineer started" eq "$(nclaude)" 1

echo "-- classic branch protection counts when rulesets do not cover it"
fx_new_env
fx_protection rules '[]'
fx_protection classic "$FULL_CLASSIC"
fx_run
check "complete classic protection: the engineer started" eq "$(nclaude)" 1
fx_new_env
fx_protection rules '[]'
fx_protection classic "$(jq -c '.enforce_admins.enabled = false' <<<"$FULL_CLASSIC")"
fx_run
check "classic protection that administrators bypass: refused" eq "$(rec $KEY '.status')" failed
check "classic protection that administrators bypass: the reason says so" has "$(rec $KEY '.reason')" 'administrators can bypass the branch protection'
fx_new_env
fx_protection rules '[{"type":"deletion"}]'
fx_protection classic "$(jq -c '.allow_deletions.enabled = true' <<<"$FULL_CLASSIC")"
fx_run
check "rulesets and classic protection that add up: the engineer started" eq "$(nclaude)" 1

echo "-- a resume checks it again"
fx_new_env
export FAKE_CLAUDE_MODE=handoff FAKE_DROP_PROTECTION=1
fx_run
unset FAKE_CLAUDE_MODE FAKE_DROP_PROTECTION
check "the first engineer started" eq "$(nclaude)" 1
check "the resume is refused" eq "$(rec $KEY '.status')" failed
check "the resume says the branch is not protected" has "$(rec $KEY '.reason')" 'is not protected'
check "the engineer was not started again" eq "$(nclaude)" 1

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
