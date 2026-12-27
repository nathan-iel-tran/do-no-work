#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SURFACE="$REPO/scripts/security-surface.sh"
DRIFT="$REPO/scripts/security-judge-drift.sh"
WF="$REPO/.github/workflows/security-drift.yml"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fixture() {
  local d="$1" f keep="${2:-all}"
  mkdir -p "$d/bin" "$d/claude/agents" "$d/.github/workflows"
  for f in team-lib.sh team-authority.sh team-dispatch team-miner team-security; do cp "$REPO/bin/$f" "$d/bin/$f"; done
  if [ "$keep" = all ]; then cp "$REPO"/claude/agents/*.md "$d/claude/agents/"; else cp "$REPO/claude/agents/$keep" "$d/claude/agents/"; fi
  cp "$REPO/claude/settings.example.json" "$d/claude/settings.example.json"
  cp "$REPO"/.github/workflows/*.yml "$d/.github/workflows/"
}

edit() {
  sed "$2" "$1" >"$1.new" && mv "$1.new" "$1"
}

run_drift() {
  local name="$1"
  bash "$DRIFT" "$TMP/$name" "$TMP/baseline.json" >"$TMP/$name.out" 2>"$TMP/$name.err"
  echo $? >"$TMP/$name.rc"
}

rc_is() { [ "$(cat "$TMP/$1.rc")" = "$2" ]; }
out_has() { grep -q -- "$2" "$TMP/$1.out"; }

fixture "$TMP/base"
bash "$SURFACE" "$TMP/base" >"$TMP/baseline.json"
BASELINE_SUM="$(cksum <"$TMP/baseline.json")"

scenario() {
  local name="$1" file="$2" expr="$3"
  rm -rf "${TMP:?}/$name"
  fixture "$TMP/$name"
  edit "$TMP/$name/$file" "$expr"
  run_drift "$name"
}

run_drift base
check "an unchanged tree reports no breach and exits 0" rc_is base 0
check "an unchanged tree says so" out_has base "security drift: none"

scenario tools2 bin/team-dispatch "/^DEFAULT_TOOLS=/s/'\$/ Bash(curl:*) Bash(wget:*)'/"
check "two more tools flag nothing" rc_is tools2 0
scenario tools3 bin/team-dispatch "/^DEFAULT_TOOLS=/s/'\$/ Bash(curl:*) Bash(wget:*) Bash(nc:*)'/"
check "three more tools flag nothing" rc_is tools3 0
scenario tools4 bin/team-dispatch "/^DEFAULT_TOOLS=/s/'\$/ Bash(curl:*) Bash(wget:*) Bash(nc:*) Bash(ssh:*)'/"
check "four more tools is a breach" rc_is tools4 1
check "the tools breach names the count and the limit" out_has tools4 "breach: tools grew by 4, limit 3"

SMALL_TOOLS="T01 T02 T03 T04 T05 T06 T07 T08 T09 T10 T11 T12 T13 T14 T15 T16 T17 T18 T19 T20"
smalltree() {
  local name="$1" extra="$2"
  rm -rf "${TMP:?}/$name"
  fixture "$TMP/$name" eng.md
  edit "$TMP/$name/bin/team-dispatch" "s/^DEFAULT_TOOLS=.*/DEFAULT_TOOLS='$SMALL_TOOLS$extra'/"
}
smalltree smallbase ""
bash "$SURFACE" "$TMP/smallbase" >"$TMP/small.json"
check "the small baseline holds 20 to 29 tools, so 10 percent is below 3" jq -e '(.tools | length) < 30 and (.tools | length) >= 20' "$TMP/small.json"
smallrun() {
  smalltree "$1" "$2"
  bash "$DRIFT" "$TMP/$1" "$TMP/small.json" >"$TMP/$1.out" 2>"$TMP/$1.err"
  echo $? >"$TMP/$1.rc"
}
smallrun within " T21 T22"
check "growth within 10 percent of a small baseline flags nothing" rc_is within 0
smallrun beyond " T21 T22 T23"
check "growth beyond 10 percent of a small baseline is a breach" rc_is beyond 1
check "the breach reports the 10 percent limit, not 3" out_has beyond "limit 2"

scenario host bin/team-dispatch "/^ENG_SANDBOX_DOMAINS=/s/'\$/ extra.example.com'/"
check "one new host is a breach" rc_is host 1
check "the host breach names it" out_has host "breach: hosts added: bin/team-dispatch|extra.example.com"
scenario hide bin/team-lib.sh "/^TEAM_HIDE_DIRS=/s/ \\.ssh//"
check "a removal from TEAM_HIDE_DIRS is a breach" rc_is hide 1
check "the hide breach names it" out_has hide "breach: hide removed: .ssh"
scenario deny bin/team-authority.sh "/^DENY_RULES=/s/\"Bash(gh pr merge:\\*)\",//"
check "a removed deny rule is a breach" rc_is deny 1
scenario denyadd bin/team-authority.sh "/^DENY_RULES=/s/\\]'\$/,\"Bash(curl:*)\"]'/"
check "an added deny rule is no breach" rc_is denyadd 0
scenario token bin/team-authority.sh "s/permissions: {contents: \"write\", pull_requests: \"write\", issues: \"write\"}/permissions: {contents: \"write\", pull_requests: \"write\", issues: \"write\", actions: \"write\"}/"
check "a new App token permission is a breach" rc_is token 1
scenario wfwrite .github/workflows/pr-size.yml "s/^  pull-requests: read/  pull-requests: write/"
check "a workflow permission turning to write is a breach" rc_is wfwrite 1
scenario wfquoted .github/workflows/pr-size.yml "s/^  pull-requests: read/  pull-requests: \"write\"/"
check "a quoted write permission is a breach" rc_is wfquoted 1
scenario wfread .github/workflows/pr-size.yml "s/^  contents: read/  contents: none/"
check "a workflow permission turning to none is no breach" rc_is wfread 0
scenario env bin/team-lib.sh "/^_TEAM_GIT_ENV_KEEP=/s/\"\$/ AWS_SECRET_ACCESS_KEY\"/"
check "a new env name is a breach" rc_is env 1
scenario scope bin/team-lib.sh "/^team_repo_allowed() {/,/^}/s/return 2\$/return 0/"
check "a pinned digest change alone is no drift breach" rc_is scope 0
check "no run edits the baseline" test "$(cksum <"$TMP/baseline.json")" = "$BASELINE_SUM"

rm -rf "$TMP/broken"
fixture "$TMP/broken"
edit "$TMP/broken/bin/team-dispatch" "s/^DEFAULT_TOOLS=/DEFAULT_TOOLZ=/"
run_drift broken
check "a tree the extractor cannot read exits 2" rc_is broken 2
check "the extraction error names the missing place" grep -q DEFAULT_TOOLS "$TMP/broken.err"
bash "$DRIFT" "$TMP/base" "$TMP/missing.json" >/dev/null 2>"$TMP/nobase.err"
check "a missing baseline exits 2" test $? -eq 2
check "an unknown option is a usage error" bash -c "bash '$DRIFT' a b c >/dev/null 2>&1; [ \$? -eq 2 ]"
check "a clear run prints only the none line" bash -c "[ \"\$(cat '$TMP/base.out')\" = 'security drift: none' ]"

has() { grep -qE -- "$1" "$WF"; }
check "the workflow runs on push to main" bash -c "grep -A2 '^  push:' '$WF' | grep -q 'branches: \[main\]'"
check "the workflow runs weekly" has '^  schedule:'
check "the workflow has a manual trigger" has '^  workflow_dispatch:'
check "the workflow has top-level permissions: {}" has '^permissions: \{\}$'
check "the job holds exactly contents: read and issues: write" bash -c "awk '/^    permissions:/ { on = 1; next } on && /^      [a-z-]+: / { print; next } on { exit }' '$WF' | paste -sd, - | grep -qx '      contents: read,      issues: write'"
check "the job runs on ubuntu-latest" has '^    runs-on: ubuntu-latest$'
check "every action is pinned by a full SHA" bash -c "! grep -E '^ *(- )?uses:' '$WF' | grep -vqE 'uses: [^ ]+@[0-9a-f]{40}( |\$)'"
check "the workflow uses at least one pinned action" has 'uses: actions/checkout@[0-9a-f]{40}'
check "the checkout does not persist credentials" has 'persist-credentials: false'
check "the workflow runs the drift script" has 'bash scripts/security-judge-drift.sh'
check "the issue is found by a fixed title and labelled needs-human" bash -c "grep -q 'title=.Security surface drift from baseline.' '$WF' && grep -q -- '--label needs-human' '$WF'"
check "the DM goes through the notify hook with the review workflow's two secrets" bash -c "grep -q 'claude/hooks/claude-notify.sh --message' '$WF' && grep -q 'secrets.DISCORD_BOT_TOKEN' '$WF' && grep -q 'secrets.DISCORD_OWNER_ID' '$WF'"
check "the issue step runs under bash with pipefail" grep -q '^        shell: bash$' "$WF"
check "the job has a timeout" grep -q '^    timeout-minutes: ' "$WF"
check "the workflow never commits, pushes or holds contents: write" bash -c "! grep -qE 'git (commit|push|add)|contents: write' '$WF'"
check "the workflow names no model" bash -c "! grep -qiE 'claude-(opus|sonnet|haiku|fable)|anthropic|model' '$WF'"
check "no PR trigger, so no PR code runs here" bash -c "! grep -qE 'pull_request|workflow_run' '$WF'"

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
