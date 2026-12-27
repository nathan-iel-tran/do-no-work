#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/bin/team-lib.sh"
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
matches() { printf '%s\n' "$1" | grep -Eq -- "$2"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
export GH_LOG="$TMP/gh.log"
export GH_FIX="$TMP/fix"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG TEAM_VERIFY_GH_TIMEOUT
mkdir -p "$HOME" "$TEAM_CONFIG_DIR" "$TEAM_STATE_DIR" "$GH_FIX" "$TMP/fakebin"

stub_install "$TMP/fakebin" gh <<'GH'
#!/bin/bash
printf '%s\n' "$*" >>"$GH_LOG"
[ -z "${GH_SLEEP:-}" ] || sleep "$GH_SLEEP"
if [ "$1 $2" = "search repos" ]; then
  while [ $# -gt 0 ]; do
    [ "$1" != --owner ] || owner="$2"
    shift
  done
  [ ! -f "$GH_FIX/topic.$owner.fail" ] || { echo "gh: HTTP 502 bad gateway" >&2; exit 1; }
  [ -f "$GH_FIX/topic.$owner.json" ] || { echo "fake gh: no fixture topic.$owner.json" >&2; exit 1; }
  cat "$GH_FIX/topic.$owner.json"
  exit 0
fi
if [ "$1 $2" = "repo list" ]; then
  owner="$3"
  [ ! -f "$GH_FIX/list.$owner.fail" ] || { echo "gh: HTTP 401 bad credentials" >&2; exit 1; }
  [ -f "$GH_FIX/list.$owner.json" ] || { echo "fake gh: no fixture list.$owner.json" >&2; exit 1; }
  cat "$GH_FIX/list.$owner.json"
  exit 0
fi
[ "$1" = api ] || { echo "fake gh: unexpected call: $*" >&2; exit 1; }
rest="${2#repos/}"
repo="${rest%%/contents/*}"
sub="${rest#*/contents/}"
case "$sub" in
  .claude/skills) key="${repo/\//__}.dir" ;;
  .claude/skills/*/SKILL.md)
    n="${sub#.claude/skills/}"
    key="${repo/\//__}.${n%/SKILL.md}"
    ;;
  *) echo "fake gh: unexpected path $sub" >&2; exit 1 ;;
esac
if [ -f "$GH_FIX/$key.404" ]; then
  echo '{"message":"Not Found"}'
  echo "gh: Not Found (HTTP 404)" >&2
  exit 1
fi
if [ -f "$GH_FIX/$key.502" ]; then
  echo "gh: Bad Gateway (HTTP 502)" >&2
  exit 1
fi
[ -f "$GH_FIX/$key.json" ] || { echo "fake gh: no fixture $key" >&2; exit 1; }
cat "$GH_FIX/$key.json"
GH
export PATH="$TMP/fakebin:$PATH"

fix() { printf '%s\n' "$2" >"$GH_FIX/$1"; }
listing() { printf '%s' "$1" | jq -Rn '[inputs | {nameWithOwner: .}]' >"$GH_FIX/list.$2.json"; }

fix o__app.dir.json '[{"name":"tighten","type":"dir"},{"name":"verify-app","type":"dir"}]'
fix o__app.verify-app.json '{"name":"SKILL.md","type":"file"}'
: >"$GH_FIX/o__api.dir.404"
: >"$GH_FIX/o__web.dir.502"
fix o__half.dir.json '[{"name":"verify-x","type":"dir"}]'
: >"$GH_FIX/o__half.verify-x.404"
fix o__plain.dir.json '[{"name":"tighten","type":"dir"},{"name":"verify-notes","type":"file"}]'
fix o__file.dir.json '{"name":"skills","type":"file"}'
fix o__junk.dir.json 'this is not json'
fix o__two.dir.json '[{"name":"verify-a","type":"dir"},{"name":"verify-b","type":"dir"}]'
: >"$GH_FIX/o__two.verify-a.404"
fix o__two.verify-b.json '{"name":"SKILL.md","type":"file"}'
fix o__flaky.dir.json '[{"name":"verify-z","type":"dir"}]'
: >"$GH_FIX/o__flaky.verify-z.502"
listing 'o/app
o/api
o/engine
o/secrets
o/web' o

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}
calls() { wc -l <"$GH_LOG" | tr -d ' '; }
reset_log() { : >"$GH_LOG"; }

MIN='{"owners":["o"],"allow_repos":["o/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine"}'
write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }
write_cfg "$MIN"

# shellcheck source=../bin/team-lib.sh
. "$LIB"
team_config_load

echo "-- team_verify_probe"
reset_log
run team_verify_probe o/app
check "a verify-* directory with a SKILL.md is with" eq "$OUT" "$(printf 'with\t')"
check "the probe asked the contents API for the conventional path" grep -qF 'api repos/o/app/contents/.claude/skills' "$GH_LOG"
check "the probe asked for the SKILL.md of the candidate" grep -qF 'contents/.claude/skills/verify-app/SKILL.md' "$GH_LOG"
check "the probe never reads a file body" bash -c '! grep -q -- "--jq\|-H" "$1"' _ "$GH_LOG"
run team_verify_probe o/api
check "a 404 on the skills directory is without" eq "$OUT" "$(printf 'without\t')"
run team_verify_probe o/half
check "a verify directory whose SKILL.md is a 404 is without" eq "$OUT" "$(printf 'without\t')"
run team_verify_probe o/plain
check "a skills directory with no verify-* directory is without" eq "$OUT" "$(printf 'without\t')"
run team_verify_probe o/file
check "a file named skills is without" eq "$OUT" "$(printf 'without\t')"
run team_verify_probe o/two
check "the second candidate counts when the first has no SKILL.md" eq "$OUT" "$(printf 'with\t')"
run team_verify_probe o/web
check "an API error is unknown" matches "$OUT" '^unknown'
check "unknown carries the error" has "$OUT" "HTTP 502"
run team_verify_probe o/junk
check "an unreadable answer is unknown" matches "$OUT" '^unknown'
run team_verify_probe o/flaky
check "an API error on the SKILL.md lookup is unknown" matches "$OUT" '^unknown'
run team_verify_probe o/missingfixture
check "a failing gh with no 404 is unknown, never without" matches "$OUT" '^unknown'
reset_log
run team_verify_probe 'o/app/../../x'
check "a malformed repo name is refused" eq "$RC" 2
check "a malformed repo name makes no gh call" eq "$(calls)" 0
printf '%s' '[{"name":"verify-slow","type":"dir"}]' >"$GH_FIX/o__slow.dir.json"
export GH_SLEEP=5
start=$SECONDS
TEAM_VERIFY_GH_TIMEOUT=1 run team_verify_probe o/slow
elapsed=$((SECONDS - start))
unset GH_SLEEP
check "a hung gh call is cut off (took ${elapsed}s)" test "$elapsed" -le 3
check "a timeout is unknown, never without" matches "$OUT" '^unknown.*timed out'

echo "-- team_verify_report"
reset_log
run team_verify_report "$TMP/scratch1"
check "report exits 1 when a repo is unknown" eq "$RC" 1
check "report lists the allowed repos only" eq "$(printf '%s\n' "$OUT" | cut -f1 | paste -sd' ' -)" "o/api o/web o/app"
check "without comes first" matches "$(printf '%s\n' "$OUT" | sed -n 1p)" '^o/api.without'
check "unknown comes second with its reason" matches "$(printf '%s\n' "$OUT" | sed -n 2p)" '^o/web.unknown.*HTTP 502'
check "with comes last" matches "$(printf '%s\n' "$OUT" | sed -n 3p)" '^o/app.with'
check "the engine repo is never probed" bash -c '! grep -q "o/engine" "$1"' _ "$GH_LOG"
check "a denied repo is never probed" bash -c '! grep -q "o/secrets" "$1"' _ "$GH_LOG"
check "the owner was listed once" eq "$(grep -c '^repo list o ' "$GH_LOG")" 1
check "the listing excludes archived repos and forks" grep -q 'repo list o --no-archived --source --limit 1000 --json nameWithOwner' "$GH_LOG"
write_cfg "$(jq -c '.allow_repos = ["o/app", "o/api", "other/foreign"] | .owners = ["o","other"]' <<<"$MIN")"
team_config_load
reset_log
run team_verify_report "$TMP/scratch2"
check "exact allow_repos entries need no repo listing" bash -c '! grep -q "^repo list" "$1"' _ "$GH_LOG"
check "exact entries are probed" eq "$(printf '%s\n' "$OUT" | cut -f1 | sort | paste -sd' ' -)" "o/api o/app other/foreign"
check "a repo with no fixture is unknown, not guessed" matches "$OUT" 'other/foreign.unknown'
write_cfg "$MIN"
team_config_load
: >"$GH_FIX/list.o.fail"
reset_log
run team_verify_report "$TMP/scratch3"
check "a failed listing exits 1" eq "$RC" 1
check "a failed listing is an unknown owner line" matches "$OUT" '^o/\*.unknown.*401'
check "a failed listing lists no repo as without" bash -c '! grep -q "without" <<<"$1"' _ "$OUT"
check "a failed listing probes nothing" bash -c '! grep -q "^api" "$1"' _ "$GH_LOG"
mv "$GH_FIX/list.o.fail" "$GH_FIX/list.o.fail.off"
jq -n '[range(0; 1000) | {nameWithOwner: "o/r\(.)"}]' >"$GH_FIX/list.o.json"
reset_log
run team_verify_report "$TMP/scratch4"
check "a listing of 1000 may be cut off and is unknown" matches "$OUT" '^o/\*.unknown.*1000'
check "a possibly truncated listing probes nothing" eq "$(grep -c '^api' "$GH_LOG" || true)" 0
listing 'o/app
o/api
o/engine
o/secrets
o/web' o
unset TEAM_CFG
run team_verify_report "$TMP/scratch5"
check "report without a loaded config exits 2" eq "$RC" 2

echo "-- topic scope"
printf '%s' '[{"fullName":"o/app","isArchived":false},{"fullName":"o/api","isArchived":false},{"fullName":"o/old","isArchived":true},{"fullName":"o/engine","isArchived":false}]' >"$GH_FIX/topic.o.json"
write_cfg "$(jq -c '. + {allow_topic: "claude-team"}' <<<"$MIN")"
team_config_load
reset_log
run team_verify_report "$TMP/scratch6"
check "a topic scope reports only the topic repos" eq "$(printf '%s\n' "$OUT" | cut -f1 | paste -sd' ' -)" "o/api o/app"
check "a topic scope exits 0 when every probe answered" eq "$RC" 0
check "a topic scope makes no repo list call" bash -c '! grep -q "^repo list" "$1"' _ "$GH_LOG"
check "a topic scope searches the topic once per owner" eq "$(grep -c '^search repos' "$GH_LOG")" 1
check "an archived or engine repo is never probed" bash -c '! grep -qE "o/old|o/engine" <(grep "^api" "$1")' _ "$GH_LOG"
: >"$GH_FIX/topic.o.fail"
run team_verify_report "$TMP/scratch7"
check "a failed topic search is an unknown owner line" matches "$OUT" '^o/\*.unknown.*o'
check "a failed topic search exits 1" eq "$RC" 1
mv "$GH_FIX/topic.o.fail" "$GH_FIX/topic.o.fail.off"
write_cfg "$MIN"
team_config_load

echo "-- team-status --coverage"
mkdir -p "$TEAM_STATE_DIR/runs"
reset_log
run "$STATUS" --coverage
check "coverage exits 1 when a repo is unknown" eq "$RC" 1
check "coverage prints the totals" matches "$OUT" '^verify coverage +3 repos: 1 with, 1 without, 1 unknown$'
check "coverage lists without first" matches "$(printf '%s\n' "$OUT" | grep -A1 '^verify coverage' | tail -n 1)" '^  without +o/api$'
check "coverage lists unknown with its reason" matches "$OUT" '^  unknown +o/web +.*HTTP 502'
check "coverage lists with last" matches "$(printf '%s\n' "$OUT" | tail -n 1)" '^  with +o/app$'
check "coverage is indented under its heading" bash -c '[ "$(grep -c "^  " <<<"$1")" -eq 3 ]' _ "$OUT"
check "coverage keeps the run sections" has "$OUT" "no runs"
rm -f "$GH_FIX/o__web.dir.502"
: >"$GH_FIX/o__web.dir.404"
run "$STATUS" --coverage
check "coverage exits 0 when every repo is known" eq "$RC" 0
check "coverage counts without correctly" matches "$OUT" '1 with, 2 without, 0 unknown'
rm -f "$GH_FIX/o__web.dir.404"
: >"$GH_FIX/o__web.dir.502"
reset_log
run "$STATUS"
check "without --coverage gh is never called" eq "$(calls)" 0
check "without --coverage there is no coverage section" lacks "$OUT" "verify coverage"
run "$STATUS" --json
check "--json never calls gh" eq "$(calls)" 0
run "$STATUS" --coverage --json
check "--coverage with --json is a usage error" eq "$RC" 2
check "--coverage with --json names both flags" has "$ERR" "--coverage"
run "$STATUS" --help
check "--help documents --coverage" has "$OUT" "--coverage"
mv "$TEAM_CONFIG_DIR/config.json" "$TEAM_CONFIG_DIR/config.json.off"
run "$STATUS" --coverage
check "no team config exits 2" eq "$RC" 2
check "no team config points at examples/team/" has "$ERR" "examples/team/"
mv "$TEAM_CONFIG_DIR/config.json.off" "$TEAM_CONFIG_DIR/config.json"
mkdir -p "$TMP/nostate"
RC=0
OUT="$(TEAM_STATE_DIR="$TMP/nostate/missing" "$STATUS" --coverage 2>"$TMP/err")" || RC=$?
check "a missing state dir still exits 2 with --coverage" eq "$RC" 2

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
