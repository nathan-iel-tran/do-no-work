#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
# shellcheck disable=SC2016 # fake gh and jq programs: the dollar variables belong to them
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DISPATCH="$REPO/bin/team-dispatch"
LIBRARIAN="$REPO/bin/team-librarian"
STATUS="$REPO/bin/team-status"
CHIEF="$REPO/claude/hooks/team-chief-context.sh"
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
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
export TEAM_TODAY="2026-12-16"
export W="$TMP/world"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_FENCE TEAM_CFG DNW_TEAM_ROLE
mkdir -p "$HOME/.local/bin" "$TMP/fakebin" "$TMP/tmp"
ln -s "$REPO/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh"
export TMPDIR="$TMP/tmp"

stub_install "$TMP/fakebin" gh <<'GH'
#!/bin/bash
printf '%s\n' "$*" >>"$W/calls.log"
owner="" label="" prev=""
for a in "$@"; do
  case "$prev" in --owner) owner="$a" ;; --label) label="$a" ;; esac
  prev="$a"
done
serve() {
  local f="$1"
  if [ -f "$f" ]; then cat "$f"; else echo '[]'; fi
}
case "${1:-} ${2:-}" in
  "search repos")
    if [ -f "$W/repos-fail-$owner" ]; then
      echo "gh: HTTP 502" >&2
      exit 1
    fi
    serve "$W/repos-$owner.json"
    ;;
  "search issues") serve "$W/issues-$owner-${label//:/-}.json" ;;
  "search prs") serve "$W/prs-$owner.json" ;;
  "api repos/"*)
    case "$2" in
      */events) echo '[{"event":"labeled","label":{"name":"ready"},"actor":{"login":"alice"},"created_at":"2026-01-01T00:00:00Z"}]' ;;
      *)
        echo "fake gh: unhandled: $*" >&2
        exit 99
        ;;
    esac
    ;;
  "api graphql") echo '{"data":{"repository":{"issue":{"title":"t","body":"b","lastEditedAt":null}}}}' ;;
  *)
    echo "fake gh: unhandled: $*" >&2
    exit 99
    ;;
esac
GH
stub_install "$TMP/fakebin" claude <<'CL'
#!/bin/bash
echo "claude $*" >>"$W/claude.log"
exit 99
CL
export PATH="$TMP/fakebin:$PATH"

issue() {
  jq -nc --arg r "$1" --argjson n "$2" '{repository: {name: ($r | split("/")[1]), nameWithOwner: $r}, number: $n, title: "Issue \($n)",
    labels: [{name: "ready"}], url: "https://github.com/\($r)/issues/\($n)", createdAt: "2026-01-01T00:0\($n):00Z"}'
}
pr() {
  jq -nc --arg r "$1" --argjson n "$2" '{repository: {name: ($r | split("/")[1]), nameWithOwner: $r}, number: $n, title: "PR \($n)",
    url: "https://github.com/\($r)/pull/\($n)", body: "## Summary\nx\n\n## Lessons\n- fact \($n)", author: {login: "alice"}}'
}
topic() { jq -nc --arg r "$1" --argjson a "$2" '{fullName: $r, isArchived: $a}'; }

BASE_CFG='{"owners":["o","p"],"allow_repos":["o/*","p/*"],"deny_repos":["o/secrets"],"label_actors":["alice"],"engine_repo":"o/engine","allow_topic":"claude-team"}'

world() {
  local cfg="${1:-$BASE_CFG}"
  rm -rf "$W" "$TEAM_CONFIG_DIR" "$TEAM_STATE_DIR"
  mkdir -p "$W" "$TEAM_CONFIG_DIR" "$TEAM_STATE_DIR/runs" "$TEAM_CONFIG_DIR/lessons"
  : >"$W/calls.log"
  printf '%s\n' "$cfg" >"$TEAM_CONFIG_DIR/config.json"
  printf '# Lessons\n' >"$TEAM_CONFIG_DIR/lessons/README.md"
  git init -q -b main "$TEAM_CONFIG_DIR"
  git -C "$TEAM_CONFIG_DIR" add -A
  git -C "$TEAM_CONFIG_DIR" commit -q -m seed
  git -C "$TEAM_CONFIG_DIR" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  jq -sc '.' <(topic o/app false) <(topic o/old true) <(topic o/secrets false) <(topic o/engine false) >"$W/repos-o.json"
  jq -sc '.' <(topic p/api false) >"$W/repos-p.json"
  jq -sc '.' <(issue o/app 1) <(issue o/other 2) <(issue o/old 3) <(issue o/secrets 4) <(issue o/engine 5) >"$W/issues-o-ready.json"
  jq -sc '.' <(issue p/api 6) >"$W/issues-p-ready.json"
  jq -sc '.' <(pr o/app 10) <(pr o/other 11) <(pr o/old 12) <(pr o/secrets 13) <(pr o/engine 14) >"$W/prs-o.json"
  jq -sc '.' <(pr p/api 15) >"$W/prs-p.json"
}

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}
searches() { grep -c '^search repos' "$W/calls.log" || true; }
no_claude() { [ ! -e "$W/claude.log" ]; }

dispatch_repos() { printf '%s\n' "$OUT" | sed -n 's/^would claim \([^#]*\)#.*/\1/p' | sort | paste -sd' ' -; }
librarian_repos() { printf '%s\n' "$OUT" | sed -n 's/^  \([^ ]*\/[^ ]*\) https:.*/\1/p' | sort | paste -sd' ' -; }
status_repos() { printf '%s\n' "$OUT" | sed -n 's/^  \([A-Za-z0-9._-]*\/[A-Za-z0-9._-]*\)$/\1/p' | sort | paste -sd' ' -; }
chief_input='{"hook_event_name":"SessionStart","source":"clear","agent_type":"chief"}'
hook() {
  RC=0
  OUT="$(printf '%s' "$chief_input" | bash "$CHIEF" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
  CTX="$(jq -r '.hookSpecificOutput.additionalContext' <<<"$OUT")"
}
hook_repos() { printf '%s\n' "$CTX" | sed -n 's/^\([A-Za-z0-9._-]*\/[A-Za-z0-9._-]*\)#[0-9]* \[ready\].*/\1/p' | sort | paste -sd' ' -; }
CTX=""

echo "-- one scope, four consumers"
world
run "$DISPATCH" --dry-run
check "dispatcher dry run exits 0" eq "$RC" 0
check "dispatcher keeps the topic repos only" eq "$(dispatch_repos)" "o/app p/api"
run "$LIBRARIAN" --dry-run
check "librarian dry run exits 0" eq "$RC" 0
check "librarian learns from the topic repos and the engine repo" eq "$(librarian_repos)" "o/app o/engine p/api"
hook
check "chief hook exits 0" eq "$RC" 0
check "chief board keeps the topic repos only" eq "$(hook_repos)" "o/app p/api"
check "chief config section names the topic" has "$CTX" "scope topic: claude-team"
check "chief config section lists the in-scope repos" has "$CTX" "in scope now: o/app, p/api"
run "$STATUS"
check "status exits 0" eq "$RC" 0
check "status lists the same repos" eq "$(status_repos)" "o/app p/api"
check "status names the topic" has "$OUT" "scope  topic claude-team  2 in scope"
check "no consumer ran claude" no_claude

echo "-- learn scope is dispatch scope plus the engine repo"
learn() { local rc=0; bash -c 'source "$1"; team_config_load >/dev/null; team_scope_init "$2" >/dev/null; "$3" "$4"' _ "$REPO/bin/team-lib.sh" "$TMP/tmp" "$1" "$2" || rc=$?; echo "$rc"; }
world
check "dispatch scope never holds the engine repo" eq "$(learn team_repo_allowed o/engine)" 1
check "learn scope holds the engine repo" eq "$(learn team_repo_learnable o/engine)" 0
check "learn scope holds the engine repo in any letter case" eq "$(learn team_repo_learnable O/ENGINE)" 0
check "learn scope needs no topic for the engine repo" eq "$(learn team_repo_learnable o/engine)" 0
check "learn scope keeps the topic rule for other repos" eq "$(learn team_repo_learnable o/other)" 1
check "learn scope holds a topic repo" eq "$(learn team_repo_learnable o/app)" 0
check "learn scope still drops deny_repos" eq "$(learn team_repo_learnable o/secrets)" 1
check "learn scope drops a repo allow_repos does not allow" eq "$(learn team_repo_learnable z/app)" 1
world "$(jq -c '.deny_repos += ["o/engine"]' <<<"$BASE_CFG")"
check "learn scope drops the engine repo when it is denied" eq "$(learn team_repo_learnable o/engine)" 1
world
git -C "$TEAM_CONFIG_DIR" remote add origin https://github.com/o/team-config.git
check "learn scope drops the private config repo" eq "$(learn team_repo_learnable o/team-config)" 1
world
: >"$W/repos-fail-o"
check "a failed topic search does not hide the engine repo" eq "$(learn team_repo_learnable o/engine)" 0
check "a failed topic search fails other repos closed" eq "$(learn team_repo_learnable o/app)" 2
world
run "$DISPATCH" --dry-run
check "the engine repo is still never dispatched" lacks "$(dispatch_repos)" "o/engine"
hook
check "the chief board never holds the engine repo" lacks "$(hook_repos)" "o/engine"
run "$STATUS"
check "status never lists the engine repo in scope" lacks "$(status_repos)" "o/engine"

echo "-- the topic search is bounded"
world
run "$DISPATCH" --dry-run
check "dispatcher ran one search per owner" eq "$(searches)" 2
check "dispatcher asked for the topic and archive state" has "$(cat "$W/calls.log")" "search repos --owner o --topic claude-team --json fullName,isArchived --limit 1000"
world
run "$LIBRARIAN" --dry-run
check "librarian ran one search per owner" eq "$(searches)" 2
world
hook
check "chief hook ran one search per owner" eq "$(searches)" 2

echo "-- key unset: nothing changes"
world '{"owners":["o","p"],"allow_repos":["o/*","p/*"],"deny_repos":["o/secrets"],"label_actors":["alice"],"engine_repo":"o/engine"}'
run "$DISPATCH" --dry-run
check "unset: dispatcher lists every allowed repo" eq "$(dispatch_repos)" "o/app o/old o/other p/api"
run "$LIBRARIAN" --dry-run
check "unset: librarian lists every allowed repo and the engine repo" eq "$(librarian_repos)" "o/app o/engine o/old o/other p/api"
hook
check "unset: chief board lists every allowed repo" eq "$(hook_repos)" "o/app o/old o/other p/api"
check "unset: chief config has no scope lines" lacks "$CTX" "scope topic"
run "$STATUS"
check "unset: status prints no scope" lacks "$OUT" "scope"
check "unset: no consumer searched repos" eq "$(searches)" 0

echo "-- a failing owner is out of scope and the run fails"
world
: >"$W/repos-fail-p"
run "$DISPATCH" --dry-run
check "dispatcher exits 1" eq "$RC" 1
check "dispatcher still lists the healthy owner" eq "$(dispatch_repos)" "o/app"
check "dispatcher logs the failing owner and reason" has "$ERR" "team: scope: p: gh search repos failed"
check "dispatcher searched the failing owner once" eq "$(grep -c -- 'search repos --owner p ' "$W/calls.log" || true)" 1
world
: >"$W/repos-fail-p"
run "$LIBRARIAN" --dry-run
check "librarian exits 1" eq "$RC" 1
check "librarian names the failing owner" has "$ERR" "p"
check "librarian lists no PR" eq "$(librarian_repos)" ""
check "librarian never reached the agent" no_claude
world
: >"$W/repos-fail-p"
hook
check "chief hook still exits 0" eq "$RC" 0
check "chief board is unavailable" has "$CTX" "board unavailable"
check "chief board lists no p repo" lacks "$CTX" "p/api#6"
check "chief says which owner failed" has "$CTX" "search failed for: p"
world
: >"$W/repos-fail-p"
run "$STATUS"
check "status exits 1" eq "$RC" 1
check "status lists the healthy owner's repo" eq "$(status_repos)" "o/app"
check "status names the failed owner" has "$OUT" "search failed for: p"
check "status prints the reason on stderr" has "$ERR" "team: scope: p:"

echo "-- status without a topic scope"
world
rm -f "$TEAM_CONFIG_DIR/config.json"
run "$STATUS"
check "status without a config exits 0" eq "$RC" 0
check "status without a config prints no scope" lacks "$OUT" "scope"
check "status without a config calls no gh" eq "$(wc -l <"$W/calls.log" | tr -d ' ')" 0
world
run "$STATUS" --json
check "status --json exits 0" eq "$RC" 0
check "status --json is still the records array" eq "$OUT" "[]"
check "status --json calls no gh" eq "$(wc -l <"$W/calls.log" | tr -d ' ')" 0
world
printf '{"owners":["o"]}\n' >"$TEAM_CONFIG_DIR/config.json"
run "$STATUS"
check "status with an invalid config exits 1" eq "$RC" 1
check "status with an invalid config says why" has "$ERR" "team: config:"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
