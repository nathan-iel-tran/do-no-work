#!/bin/bash
# shellcheck disable=SC2016 # bash -c scripts and test inputs hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
SECRETS='AWS_SECRET_ACCESS_KEY=aws-secret AWS_ACCESS_KEY_ID=aws-id NPM_TOKEN=npm-tok SSH_AUTH_SOCK=/tmp/agent.sock GH_TOKEN=gh-tok GITHUB_TOKEN=ghp-tok DOCKER_AUTH_CONFIG=docker CUSTOM_PLAIN=plain MYREPO_FLAG=on'
envfile() { claude_file fullenv; }
var_present() { grep -q "^$1=" "$(envfile)"; }
var_is() { [ "$(grep "^$1=" "$(envfile)" | head -n 1 | cut -d= -f2-)" = "$2" ]; }
absent() { ! var_present "$1"; }
plant() {
  local pair
  for pair in $SECRETS CLAUDE_CODE_OAUTH_TOKEN=oauth-tok ANTHROPIC_API_KEY=api-key LC_ALL=C TERM=xterm-256color; do
    export "${pair?}"
  done
}
unplant() {
  local pair
  for pair in $SECRETS CLAUDE_CODE_OAUTH_TOKEN=x ANTHROPIC_API_KEY=x LC_ALL=x TERM=x; do
    unset "${pair%%=*}"
  done
}

echo "-- the engineer starts with an allowlisted environment"
fx_new_env
plant
export FAKE_COMMIT_FILE='feature.txt=hello'
fx_run
unset FAKE_COMMIT_FILE
unplant
check "the engineer started" eq "$(nclaude)" 1
for v in AWS_SECRET_ACCESS_KEY AWS_ACCESS_KEY_ID NPM_TOKEN SSH_AUTH_SOCK DOCKER_AUTH_CONFIG CUSTOM_PLAIN MYREPO_FLAG; do
  check "absent: $v" absent "$v"
done
check "the dispatcher's GH_TOKEN is not passed, the run's own token is" var_is GH_TOKEN ghs_FakeToken1
check "the dispatcher's GITHUB_TOKEN is not passed, the run's own token is" var_is GITHUB_TOKEN ghs_FakeToken1
check "present: PATH" var_present PATH
check "present: HOME is the real home" var_is HOME "$T/home"
check "present: the OAuth token" var_is CLAUDE_CODE_OAUTH_TOKEN oauth-tok
check "present: the API key" var_is ANTHROPIC_API_KEY api-key
check "present: LC_ALL" var_is LC_ALL C
check "present: TERM" var_is TERM xterm-256color
check "present: the role" var_is DNW_TEAM_ROLE eng
check "present: the run key" var_is TEAM_KEY "$KEY"
check "present: a variable matched by an eng_env prefix glob" var_present FAKE_PR_URL
check "the run still ends pr" eq "$(rec $KEY '.status')" pr

echo "-- eng_env in the owner's config"
fx_new_env
fx_cfg '. + {eng_env: ["FAKE*", "CUSTOM_PLAIN", "GH_TOKEN"]}'
plant
fx_run
unplant
check "eng_env: a plain name passes" var_is CUSTOM_PLAIN plain
check "eng_env: listing GH_TOKEN cannot pass the owner's token, the run's own wins" var_is GH_TOKEN ghs_FakeToken1
check "eng_env: a name not listed stays out" absent MYREPO_FLAG
check "eng_env: other credentials stay out" absent AWS_SECRET_ACCESS_KEY

echo "-- env in the repo's team.json"
fx_new_env
fx_remote_file o/app .claude/team.json '{"env":["MYREPO_FLAG","NOT_SET_ANYWHERE"]}'
plant
fx_run
unplant
check "team.json env: a listed variable passes" var_is MYREPO_FLAG on
check "team.json env: a name the dispatcher does not have is not invented" absent NOT_SET_ANYWHERE
check "team.json env: an unlisted variable stays out" absent CUSTOM_PLAIN
check "team.json env: credentials stay out" absent NPM_TOKEN
check "team.json env: the stored copy keeps the names" eq "$(jq -c '.env' "$TEAM_STATE_DIR/runs/$KEY.declared")" '["MYREPO_FLAG","NOT_SET_ANYWHERE"]'
fx_new_env
fx_remote_file o/app .claude/team.json '{"env":["GH_TOKEN"]}'
plant
fx_run
unplant
check "team.json env: a credential name fails the run" eq "$(rec $KEY '.status')" failed
check "team.json env: the reason names the variable" has "$(rec $KEY '.reason')" 'env GH_TOKEN is not allowed'
check "team.json env: no engineer started" eq "$(nclaude)" 0

echo "-- the engineer cannot skip hooks or push to the default branch"
fx_new_env
fx_run
deny="$(jq -c '.permissions.deny' "$TEAM_STATE_DIR/runs/o__app__1.settings")"
for r in 'Bash(gh pr merge:*)' 'Bash(gh issue edit:*)' 'Bash(gh pr edit:*)' 'Bash(gh label:*)' \
  'Bash(gh api:*)' 'Bash(git push --force:*)' 'Bash(git push -f:*)' 'Bash(git push --no-verify:*)' \
  'Bash(git push origin main:*)' 'Bash(git push origin master:*)' 'Bash(git commit --no-verify:*)' 'Bash(git commit -n:*)' \
  'Bash(git config:*)' 'Bash(git -c:*)' 'Bash(git -*)' 'Bash(git * --no-v*)' \
  'Bash(git commit -n*)' 'Bash(git commit * -n*)' 'Bash(git push *refs/heads/*)' 'Bash(git push *:heads/*)' \
  'Bash(git push * main)' 'Bash(git push * master)' 'Bash(git push * main *)' 'Bash(git push * master *)' \
  'Bash(git push *:main)' 'Bash(git push *:master)' 'Bash(git push *+main)' 'Bash(git push *+master)' \
  'Bash(git push * --force)' 'Bash(git push * --force *)' 'Bash(git push * -f)' 'Bash(git push * -f *)' \
  'Bash(git push *--m*)' 'Bash(git push *--b*)' 'Bash(git push *--al*)'; do
  check "deny: $r" eq "$(jq -r --arg r "$r" 'index($r) != null' <<<"$deny")" true
done
check "deny: the first six rules keep their order" eq "$(jq -c '.[0:6]' <<<"$deny")" '["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)"]'
for r in 'Bash(git commit --no-verify:*)' 'Bash(git commit -n:*)' 'Bash(git push --no-verify:*)' 'Bash(git push origin main:*)' 'Bash(git push -f:*)' 'Bash(git config:*)' 'Bash(git -c:*)'; do
  fx_new_env
  fx_remote_file o/app .claude/team.json "$(jq -nc --arg r "$r" '{allow: [$r]}')"
  fx_run
  case "$r" in
    *' *'*) want='wildcard' ;;
    *) want='not a known test or lint runner' ;;
  esac
  check "a repo cannot allow $r" has "$(rec $KEY '.reason')" "$want"
done

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
