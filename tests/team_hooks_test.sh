#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHIEF="$REPO/claude/hooks/team-chief-context.sh"
BUDGET="$REPO/claude/hooks/team-context-budget.sh"
EXAMPLE="$REPO/claude/settings.example.json"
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
jqt() { jq -e "$@" >/dev/null; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
export TEAM_TODAY="2026-12-16"
export GH_LOG="$TMP/gh.log"
export GH_DIR="$TMP/gh"
FAKEBIN="$TMP/fakebin"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_FENCE TEAM_CFG DNW_TEAM_ROLE GH_SLEEP GH_SLEEP_HEAD GH_FAIL GH_SLEEP_LABEL GH_SLEEP_LIST GH_FAIL_LABEL GH_FAIL_ONCE GH_CONC_DIR GH_CONC_LOG GH_SLEEP_SEARCH
mkdir -p "$HOME/.local/bin" "$HOME/mem" "$HOME/kb" "$TEAM_CONFIG_DIR" "$GH_DIR" "$FAKEBIN"
ln -s "$REPO/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh"
export PATH="$FAKEBIN:$PATH"

stub_install "$FAKEBIN" gh <<'GH'
#!/bin/bash
printf '%s\n' "$*" >>"$GH_LOG"
[ -z "${GH_SLEEP:-}" ] || sleep "$GH_SLEEP"
[ "$1" != label ] || [ -z "${GH_SLEEP_LABEL:-}" ] || sleep "$GH_SLEEP_LABEL"
case "$2" in */commits/HEAD) [ -z "${GH_SLEEP_HEAD:-}" ] || exec sleep "$GH_SLEEP_HEAD" ;; esac
[ "$1 $2" != "repo list" ] || [ -z "${GH_SLEEP_LIST:-}" ] || sleep "$GH_SLEEP_LIST"
if [ "${GH_FAIL:-0}" != 0 ]; then
  echo "gh: HTTP 502" >&2
  exit 1
fi
if [ "$1 $2" = "repo list" ]; then
  f="$GH_DIR/list.$3.json"
  [ -f "$f" ] || { echo "fake gh: no fixture $f" >&2; exit 1; }
  cat "$f"
  exit 0
fi
if [ "$1" = api ]; then
  rest="${2#repos/}"
  case "$rest" in
    */commits/HEAD)
      key="${rest%/commits/HEAD}"
      key="${key/\//__}.head"
      if [ -f "$GH_DIR/$key" ]; then cat "$GH_DIR/$key"; exit 0; fi
      echo "gh: Not Found (HTTP 404)" >&2
      exit 1
      ;;
  esac
  repo="${rest%%/contents/*}"
  sub="${rest#*/contents/}"
  case "$sub" in
    .claude/skills) key="${repo/\//__}.dir" ;;
    .claude/skills/*/SKILL.md) n="${sub#.claude/skills/}"; key="${repo/\//__}.${n%/SKILL.md}" ;;
    *) echo "fake gh: unexpected path $sub" >&2; exit 1 ;;
  esac
  if [ -f "$GH_DIR/$key.404" ]; then echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
  if [ -f "$GH_DIR/$key.json" ]; then cat "$GH_DIR/$key.json"; exit 0; fi
  echo "gh: Bad Gateway (HTTP 502)" >&2
  exit 1
fi
if [ "$1 $2" = "label list" ]; then
  repo="" prev=""
  for a in "$@"; do [ "$prev" != -R ] || repo="$a"; prev="$a"; done
  k="${repo/\//__}"
  [ ! -f "$GH_DIR/labels.$k.fail" ] || { echo "gh: HTTP 500 listing labels" >&2; exit 1; }
  if [ -f "$GH_DIR/labels.$k.json" ]; then cat "$GH_DIR/labels.$k.json"; else echo '[]'; fi
  exit 0
fi
if [ "$1 $2" = "label create" ]; then
  repo="" prev=""
  for a in "$@"; do [ "$prev" != -R ] || repo="$a"; prev="$a"; done
  [ ! -f "$GH_DIR/labelcreate.${repo/\//__}.$3.fail" ] || { echo "gh: HTTP 403 creating $3" >&2; exit 1; }
  exit 0
fi
owner="" label=""
sub="$1 $2"
while [ $# -gt 0 ]; do
  case "$1" in
    --owner) owner="$2"; shift ;;
    --label) label="$2"; shift ;;
  esac
  shift
done
if [ "$sub" = "search repos" ]; then
  [ ! -f "$GH_DIR/$owner.repos.fail" ] || { echo "gh: HTTP 502" >&2; exit 1; }
  cat "$GH_DIR/$owner.repos.json" 2>/dev/null || echo '[]'
  exit 0
fi
f="$GH_DIR/$owner.${label//:/-}.json"
if [ "$sub" = "search issues" ]; then
  case " ${GH_FAIL_LABEL:-} " in *" $label "*) echo "gh: HTTP 502 for $label" >&2; exit 1 ;; esac
  if [ "${GH_FAIL_ONCE:-}" = "$label" ] && mkdir "$GH_DIR/once.$label" 2>/dev/null; then
    echo "gh: HTTP 502 once for $label" >&2
    exit 1
  fi
  if [ -n "${GH_CONC_DIR:-}" ]; then
    touch "$GH_CONC_DIR/$$"
    sleep "${GH_SLEEP_SEARCH:-1}"
    ls "$GH_CONC_DIR" | wc -l | tr -d ' ' >>"$GH_CONC_LOG"
    rm -f "$GH_CONC_DIR/$$"
  fi
fi
[ -f "$f" ] || { echo "fake gh: no fixture $f" >&2; exit 1; }
cat "$f"
GH

CFG='{"owners":["o"],"allow_repos":["o/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine","concurrency":2,"memory_index":"~/mem/MEMORY.md","daily_log":"~/kb/daily-log.md"}'
write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }

LONGLINE="$(printf 'x%.0s' $(seq 1 300))"
{
  echo "CHIEF-MARKER first line"
  echo "$LONGLINE"
  for i in $(seq 3 160); do echo "chief line $i"; done
} >"$TEAM_CONFIG_DIR/chief.md"
for i in $(seq 1 100); do echo "mem line $i"; done >"$HOME/mem/MEMORY.md"
cat >"$HOME/kb/daily-log.md" <<'LOG'
# daily log

## 2026-12-15
- yesterday-marker

## 2026-12-16
- today-marker meeting
### goals
- ship wp4 goal
## 2026-12-14
- older-marker
LOG

printf '%s' '[
 {"repository":{"name":"app","nameWithOwner":"o/app"},"number":12,"title":"Add dark mode"},
 {"repository":{"name":"engine","nameWithOwner":"o/engine"},"number":3,"title":"engine-issue"},
 {"repository":{"name":"secrets","nameWithOwner":"o/secrets"},"number":4,"title":"secret-issue"},
 {"repository":{"name":"elsewhere","nameWithOwner":"other/elsewhere"},"number":5,"title":"foreign-issue"},
 {"repository":{"name":"api","nameWithOwner":"o/api"},"number":7,"title":"line\nbreak\u001b[31m injected"}
]' >"$GH_DIR/o.ready.json"
printf '%s' '[{"repository":{"name":"api","nameWithOwner":"o/api"},"number":9,"title":"Fix auth"}]' >"$GH_DIR/o.claimed-eng.json"
printf '%s' '[
 {"repository":{"name":"app","nameWithOwner":"o/app"},"number":21,"title":"Which column order?"},
 {"repository":{"name":"engine","nameWithOwner":"o/engine"},"number":22,"title":"engine-question"},
 {"repository":{"name":"secrets","nameWithOwner":"o/secrets"},"number":23,"title":"secret-question"},
 {"repository":{"name":"elsewhere","nameWithOwner":"other/elsewhere"},"number":24,"title":"foreign-question"},
 {"repository":{"name":"api","nameWithOwner":"o/api"},"number":25,"title":"line\nbreak\u001b[31m question"}
]' >"$GH_DIR/o.question.json"

printf '%s' '[{"nameWithOwner":"o/app"},{"nameWithOwner":"o/api"},{"nameWithOwner":"o/engine"},{"nameWithOwner":"o/secrets"},{"nameWithOwner":"o/web"},{"nameWithOwner":"o/db"}]' >"$GH_DIR/list.o.json"
printf '%s' '[{"name":"tighten","type":"dir"},{"name":"verify-app","type":"dir"}]' >"$GH_DIR/o__app.dir.json"
printf '%s' '{"name":"SKILL.md","type":"file"}' >"$GH_DIR/o__app.verify-app.json"
: >"$GH_DIR/o__api.dir.404"
: >"$GH_DIR/o__web.dir.404"

OUT="" ERR="" RC=0
run_hook() {
  local hook="$1" input="$2"
  shift 2
  RC=0
  OUT="$(printf '%s' "$input" | env "$@" bash "$hook" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

start_input() {
  jq -nc --arg s "$1" --arg a "${2:-}" \
    '{hook_event_name:"SessionStart",session_id:"s1",cwd:"/tmp",source:$s} + (if $a == "" then {} else {agent_type:$a} end)'
}
ctx() { jq -r '.hookSpecificOutput.additionalContext' <<<"$OUT"; }
valid_session_start() { jq -e '.hookSpecificOutput.hookEventName == "SessionStart" and (.hookSpecificOutput.additionalContext | type == "string")' <<<"$OUT" >/dev/null; }
no_long_lines() { [ "$(ctx | awk 'length > 180 { n++ } END { print n + 0 }')" -eq 0 ]; }

echo "-- chief hook: activation"
write_cfg "$CFG"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup)"
check "ordinary session prints nothing" eq "$OUT" ""
check "ordinary session exits 0" eq "$RC" 0
check "ordinary session never calls gh" eq "$(wc -l <"$GH_LOG" | tr -d ' ')" 0
run_hook "$CHIEF" "$(start_input startup general-purpose)"
check "other agent_type prints nothing" eq "$OUT" ""
run_hook "$CHIEF" "$(start_input startup)" DNW_TEAM_ROLE=eng
check "DNW_TEAM_ROLE=eng prints nothing" eq "$OUT" ""
run_hook "$CHIEF" "not json at all"
check "garbage input without role prints nothing" eq "$OUT" ""
check "garbage input without role exits 0" eq "$RC" 0
check "garbage input is reported on stderr" has "$ERR" "not JSON"
run_hook "$CHIEF" "not json at all" DNW_TEAM_ROLE=chief
check "garbage input with role still emits context" valid_session_start
check "garbage input with role exits 0" eq "$RC" 0
run_hook "$CHIEF" "" DNW_TEAM_ROLE=chief
check "empty input with role emits context" valid_session_start

echo "-- chief hook: context"
for src in startup clear compact; do
  run_hook "$CHIEF" "$(start_input "$src" chief)"
  check "agent_type chief on $src emits SessionStart JSON" valid_session_start
  check "agent_type chief on $src exits 0" eq "$RC" 0
done
run_hook "$CHIEF" "$(start_input clear)" DNW_TEAM_ROLE=chief
check "DNW_TEAM_ROLE=chief without agent_type emits context" valid_session_start
run_hook "$CHIEF" "$(start_input clear chief)"
C="$(ctx)"
check "config section lists owners" has "$C" "owners: o"
check "config section lists allowed repos" has "$C" "allowed repos: o/*"
check "config section lists denied repos" has "$C" "o/engine, o/secrets"
check "config section lists concurrency" has "$C" "concurrency: 2"
check "chief.md text present" has "$C" "CHIEF-MARKER first line"
check "chief.md clipped to 150 lines" has "$C" "chief line 150"
check "chief.md lines past 150 dropped" lacks "$C" "chief line 151"
check "memory index present" has "$C" "mem line 80"
check "memory index clipped to 80 lines" lacks "$C" "mem line 81"
check "daily log has today's section" has "$C" "today-marker meeting"
check "daily log keeps sub-headings of today" has "$C" "ship wp4 goal"
check "daily log drops yesterday" lacks "$C" "yesterday-marker"
check "daily log drops the next section" lacks "$C" "older-marker"
check "board lists a ready issue" has "$C" "o/app#12 [ready] Add dark mode"
check "board lists a claimed issue" has "$C" "o/api#9 [claimed:eng] Fix auth"
check "board drops the engine repo" lacks "$C" "engine-issue"
check "board drops deny_repos" lacks "$C" "secret-issue"
check "board drops repos outside allow_repos" lacks "$C" "foreign-issue"
check "board title is one clean line" has "$C" "o/api#7 [ready] line break [31m injected"
check "no line is longer than 180 chars" no_long_lines
check "board marks titles as untrusted" has "$C" "untrusted"
check "gh searched ready" grep -q -- "--label ready" "$GH_LOG"
check "gh searched claimed:eng" grep -q -- "--label claimed:eng" "$GH_LOG"
check "gh searched the owner" grep -q -- "--owner o" "$GH_LOG"

echo "-- chief hook: open questions"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
board_part="$(printf '%s\n' "$C" | awk '/^=== board ===/ { on = 1; next } on')"
question_part="$(printf '%s\n' "$C" | awk '/^=== open questions ===/ { on = 1; next } /^=== board ===/ { on = 0 } on')"
check "open questions section is present" has "$C" "=== open questions ==="
check "open questions come before the board" test "$(printf '%s\n' "$C" | grep -n '^=== open questions ===' | cut -d: -f1)" -lt "$(printf '%s\n' "$C" | grep -n '^=== board ===' | cut -d: -f1)"
check "a question issue is listed" has "$question_part" "o/app#21 [question] Which column order?"
check "a question in another allowed repo is listed with a clean title" has "$question_part" "o/api#25 [question] line break [31m question"
check "questions drop the engine repo" lacks "$C" "engine-question"
check "questions drop deny_repos" lacks "$C" "secret-question"
check "questions drop repos outside allow_repos" lacks "$C" "foreign-question"
check "question lines are not repeated in the board section" lacks "$board_part" "[question]"
check "ready lines are not in the questions section" lacks "$question_part" "[ready]"
check "the questions section says who answers" has "$question_part" "untrusted"
check "gh searched the question label" grep -q -- "--label question" "$GH_LOG"
check "questions keep no line over 180 chars" no_long_lines
cp "$GH_DIR/o.question.json" "$GH_DIR/o.question.json.keep"
printf '[]' >"$GH_DIR/o.question.json"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "no open questions is stated" has "$C" "no open question issues in allowed repos"
check "no open questions keeps the board" has "$C" "o/app#12 [ready] Add dark mode"
mv "$GH_DIR/o.question.json.keep" "$GH_DIR/o.question.json"
mv "$GH_DIR/o.question.json" "$GH_DIR/o.question.json.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "a failing question query makes the board unavailable" has "$C" "board unavailable"
check "a failing question query leaves no partial lines" lacks "$C" "o/app#12"
check "a failing question query still exits 0" eq "$RC" 0
mv "$GH_DIR/o.question.json.off" "$GH_DIR/o.question.json"
check "gh searched open issues" grep -q -- "--state open" "$GH_LOG"

echo "-- chief hook: verify coverage"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
verify_part="$(printf '%s\n' "$C" | awk '/^=== verify coverage ===/ { on = 1; next } /^=== / { on = 0 } on')"
check "verify coverage section is present" has "$C" "=== verify coverage ==="
check "verify coverage comes after the board" test "$(printf '%s\n' "$C" | grep -n '^=== board ===' | cut -d: -f1)" -lt "$(printf '%s\n' "$C" | grep -n '^=== verify coverage ===' | cut -d: -f1)"
check "repos without a verify skill are listed" has "$verify_part" "without a verify skill (2):"
check "o/api is listed as a candidate" has "$verify_part" "  o/api"
check "o/web is listed as a candidate" has "$verify_part" "  o/web"
check "a repo with a verify skill is not listed as a candidate" lacks "$verify_part" "  o/app"
check "the with count is stated" has "$verify_part" "with a verify skill: 1"
check "a repo that could not be checked is listed apart" has "$verify_part" "could not check (1):"
check "the unknown repo is named with its reason" has "$verify_part" "  o/db  gh: Bad Gateway (HTTP 502)"
check "the unknown repo is not listed as without" bash -c '! grep -B1 -A3 "without a verify skill" <<<"$1" | grep -q "o/db"' _ "$verify_part"
check "the section says the chief decides and files nothing itself" has "$verify_part" "the chief decides"
check "the engine repo is not probed" bash -c '! grep -q "o/engine/contents" "$1"' _ "$GH_LOG"
check "a denied repo is not probed" bash -c '! grep -q "o/secrets/contents" "$1"' _ "$GH_LOG"
check "the hook files no issue and edits no label" bash -c '! grep -qE "^issue |^label (edit|delete)|^pr " "$1"' _ "$GH_LOG"
check "candidate lines keep under 180 chars" no_long_lines
check "verify coverage leaves the hook exit at 0" eq "$RC" 0
check "verify coverage output is valid JSON" valid_session_start
: >"$GH_DIR/o__db.dir.404"
rm -f "$GH_DIR/o__api.dir.404" "$GH_DIR/o__web.dir.404"
printf '%s' '[{"name":"verify-x","type":"dir"}]' >"$GH_DIR/o__api.dir.json"
printf '%s' '[{"name":"verify-x","type":"dir"}]' >"$GH_DIR/o__web.dir.json"
printf '%s' '{"type":"file"}' >"$GH_DIR/o__api.verify-x.json"
printf '%s' '{"type":"file"}' >"$GH_DIR/o__web.verify-x.json"
rm -f "$GH_DIR/o__db.dir.404"
printf '%s' '[{"name":"verify-x","type":"dir"}]' >"$GH_DIR/o__db.dir.json"
printf '%s' '{"type":"file"}' >"$GH_DIR/o__db.verify-x.json"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "every repo covered says so" has "$C" "with a verify skill: 4"
check "no candidates when every repo is covered" lacks "$C" "without a verify skill ("
rm -f "$GH_DIR"/o__api.* "$GH_DIR"/o__web.* "$GH_DIR"/o__db.*
: >"$GH_DIR/o__api.dir.404"
: >"$GH_DIR/o__web.dir.404"
mv "$GH_DIR/list.o.json" "$GH_DIR/list.o.json.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "a failed repo listing is reported as could not check" has "$C" "o/*"
check "a failed repo listing leaves the board" has "$C" "o/app#12 [ready] Add dark mode"
check "a failed repo listing exits 0" eq "$RC" 0
mv "$GH_DIR/list.o.json.off" "$GH_DIR/list.o.json"
: >"$GH_LOG"
GH_FAIL=1 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "a failed board skips the coverage section with a note" has "$C" "not checked"
check "a failed board makes no coverage call" eq "$(grep -c '^api \|^repo list' "$GH_LOG" || true)" 0
check "a failed board does not add a board unavailable line" eq "$(printf '%s\n' "$C" | grep -c 'board unavailable')" 2
check "a failed board still exits 0" eq "$RC" 0

echo "-- chief hook: optional sections"
write_cfg "$(jq -c '.memory_index = "" | .daily_log = ""' <<<"$CFG")"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "memory index skipped when unset" lacks "$C" "=== memory index ==="
check "daily log skipped when unset" lacks "$C" "=== daily log"
check "board still present" has "$C" "o/app#12"
write_cfg "$(jq -c '.memory_index = "~/mem/gone.md" | .daily_log = "~/kb/gone.md"' <<<"$CFG")"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "unreadable memory index is reported" has "$C" "not readable: $HOME/mem/gone.md"
check "unreadable daily log is reported" has "$C" "not readable: $HOME/kb/gone.md"
check "unreadable files do not drop the board" has "$C" "o/app#12"
write_cfg "$CFG"
TEAM_TODAY=2027-01-01 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "no daily-log section today says so" has "$C" "no entry today"
check "other days stay out" lacks "$C" "today-marker"
mv "$TEAM_CONFIG_DIR/chief.md" "$TEAM_CONFIG_DIR/chief.md.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "missing chief.md is reported" has "$C" "chief.md"
check "missing chief.md keeps the board" has "$C" "o/app#12"
mv "$TEAM_CONFIG_DIR/chief.md.off" "$TEAM_CONFIG_DIR/chief.md"

echo "-- chief hook: board failures"
GH_FAIL=1 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "failing gh gives board unavailable" has "$C" "board unavailable"
check "failing gh marks the questions section unavailable too" eq "$(printf '%s\n' "$C" | grep -c 'board unavailable')" 2
check "failing gh keeps chief.md" has "$C" "CHIEF-MARKER first line"
check "failing gh keeps the daily log" has "$C" "today-marker meeting"
check "failing gh exits 0" eq "$RC" 0
check "failing gh output is valid JSON" valid_session_start
start=$SECONDS
GH_SLEEP=10 run_hook "$CHIEF" "$(start_input startup chief)"
elapsed=$((SECONDS - start))
C="$(ctx)"
check "slow gh gives board unavailable" has "$C" "board unavailable"
check "slow gh: the cap that bound is named" has "$C" "gh took longer than 4s"
GH_SLEEP=10 run_hook "$CHIEF" "$(start_input startup chief)" TEAM_CHIEF_HOOK_DEADLINE=2
C="$(ctx)"
check "deadline-cut board says the time budget, not a gh timeout" has "$C" "time budget spent"
check "deadline-cut board does not blame the 4s gh cap" lacks "$C" "gh took longer than"
check "slow gh returns within 6s (took ${elapsed}s)" test "$elapsed" -le 6
check "slow gh keeps the memory index" has "$C" "mem line 80"
check "slow gh exits 0" eq "$RC" 0
mv "$GH_DIR/o.claimed-eng.json" "$GH_DIR/o.claimed-eng.json.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "one failing query makes the whole board unavailable" has "$C" "board unavailable"
check "no partial board lines" lacks "$C" "o/app#12"
mv "$GH_DIR/o.claimed-eng.json.off" "$GH_DIR/o.claimed-eng.json"
printf '[]' >"$GH_DIR/o.ready.json.empty"
cp "$GH_DIR/o.ready.json" "$GH_DIR/o.ready.json.keep"
cp "$GH_DIR/o.ready.json.empty" "$GH_DIR/o.ready.json"
printf '[]' >"$GH_DIR/o.claimed-eng.json"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "empty board is stated" has "$C" "no open ready or claimed:eng issues"
mv "$GH_DIR/o.ready.json.keep" "$GH_DIR/o.ready.json"
printf '%s' '[{"repository":{"name":"api","nameWithOwner":"o/api"},"number":9,"title":"Fix auth"}]' >"$GH_DIR/o.claimed-eng.json"

echo "-- chief hook: board fetches run in parallel"
CFG2="$(jq -c '.owners = ["o", "p"] | .allow_repos = ["o/*", "p/*"]' <<<"$CFG")"
write_cfg "$CFG2"
printf '%s' '[{"repository":{"name":"web","nameWithOwner":"p/web"},"number":31,"title":"P ready"}]' >"$GH_DIR/p.ready.json"
printf '%s' '[{"repository":{"name":"web","nameWithOwner":"p/web"},"number":32,"title":"P claimed"}]' >"$GH_DIR/p.claimed-eng.json"
printf '%s' '[]' >"$GH_DIR/p.question.json"
printf '%s' '[]' >"$GH_DIR/list.p.json"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
board_part="$(printf '%s\n' "$C" | awk '/^=== board ===/ { on = 1; next } /^=== / { on = 0 } on' | grep '^[op]/')"
expected_board="$(printf '%s\n' \
  'o/app#12 [ready] Add dark mode' \
  'o/api#7 [ready] line break [31m injected' \
  'o/api#9 [claimed:eng] Fix auth' \
  'p/web#31 [ready] P ready' \
  'p/web#32 [claimed:eng] P claimed')"
check "parallel board equals the serial board: owner order, then label order" eq "$board_part" "$expected_board"
CONC="$TMP/conc"
mkdir -p "$CONC"
: >"$TMP/conc.log"
GH_CONC_DIR="$CONC" GH_CONC_LOG="$TMP/conc.log" run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "the six board searches overlap" test "$(sort -n "$TMP/conc.log" | tail -n 1)" -ge 6
check "six searches ran" eq "$(wc -l <"$TMP/conc.log" | tr -d ' ')" 6
check "an overlapped board is the same board" has "$C" "p/web#32 [claimed:eng] P claimed"
GH_FAIL_LABEL="claimed:eng" run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "a failing fetch is reported with its error" has "$C" "gh exited 1: gh: HTTP 502 for claimed:eng"
check "a failing fetch makes both sections unavailable" eq "$(printf '%s\n' "$C" | grep -c 'board unavailable')" 2
check "a failing fetch leaves no partial board lines" lacks "$C" "p/web#31"
check "a failing fetch still exits 0" eq "$RC" 0
GH_FAIL_LABEL="ready claimed:eng" run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "with several failures the first in serial order is reported" has "$C" "gh exited 1: gh: HTTP 502 for ready"
write_cfg "$(jq -c '.owners = ["o", "o"]' <<<"$CFG")"
GH_FAIL_ONCE=ready run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "a duplicate owner keeps its own scratch files, so one failed call is reported" has "$C" "gh exited 1: gh: HTTP 502 once for ready"
rm -rf "$GH_DIR/once.ready"
rm -f "$GH_DIR/p.ready.json" "$GH_DIR/p.claimed-eng.json" "$GH_DIR/p.question.json" "$GH_DIR/list.p.json"
write_cfg "$CFG"

echo "-- chief hook: board cap"
jq -nc '[range(1; 61) | {repository:{name:"app",nameWithOwner:"o/app"},number:.,title:"cap-\(.)"}]' >"$GH_DIR/o.ready.json"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
board_lines="$(printf '%s\n' "$C" | awk '/^=== board ===/ { on = 1; next } on' | grep -c '^o/' || true)"
check "board is capped at 40 lines (got $board_lines)" test "$board_lines" -le 40
check "board says how many are hidden" has "$C" "more"
git -C "$REPO" show HEAD:examples/team/config.json >/dev/null 2>&1 || true

echo "-- chief hook: topic scope"
TOPIC_CFG="$(jq -c '. + {allow_topic: "claude-team"}' <<<"$CFG")"
printf '%s' '[{"fullName":"o/app","isArchived":false},{"fullName":"o/gone","isArchived":false},{"fullName":"o/old","isArchived":true},{"fullName":"o/secrets","isArchived":false},{"fullName":"o/engine","isArchived":false}]' >"$GH_DIR/o.repos.json"
write_cfg "$TOPIC_CFG"
printf '0123456789abcdef0123456789abcdef01234567\n' >"$GH_DIR/o__app.head"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "topic: exits 0" eq "$RC" 0
check "topic: config names the topic" has "$C" "scope topic: claude-team"
check "topic: config lists only the in-scope repos" has "$C" "in scope now: o/app, o/gone"$'\n'
check "topic: archived, denied and engine repos are not in scope" lacks "$(printf '%s\n' "$C" | grep '^in scope now')" "o/old"
check "topic: board keeps the topic repo" has "$C" "o/app#1 [ready] cap-1"
check "topic: board drops an allowed repo without the topic" lacks "$C" "o/api#"
check "topic: question list drops it too" lacks "$C" "line break"
check "topic: board still drops the engine and denied repos" lacks "$C" "engine-issue"
check "topic: heads section lists the default branch SHA" has "$C" "o/app  0123456789abcdef0123456789abcdef01234567"
check "topic: heads section says where to read" has "$C" "default branch heads"
check "topic: a repo whose head cannot be read says so" has "$C" "o/gone  unavailable"
check "topic: one repo search for the owner" eq "$(grep -c '^search repos' "$GH_LOG")" 1
check "topic: the search asks for the topic" grep -q -- "--topic claude-team" "$GH_LOG"
check "topic: no line is longer than 180 chars" no_long_lines
jq -nc '[range(1; 46) | {fullName: "o/r\(.)", isArchived: false}]' >"$GH_DIR/o.repos.json"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "topic: the scope list is capped at 40 repos" has "$C" "... 5 more"
check "topic: heads are read for at most 40 repos" test "$(grep -c 'commits/HEAD' "$GH_LOG")" -le 40
check "topic: exactly 40 repos are listed" eq "$(printf '%s\n' "$C" | grep '^in scope now' | awk -F', ' '{ print NF }')" 41
: >"$GH_DIR/o.repos.fail"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "topic failure: exits 0" eq "$RC" 0
check "topic failure: output is valid JSON" valid_session_start
check "topic failure: names the owner that failed" has "$C" "search failed for: o"
check "topic failure: says the reason" has "$C" "scope error: team: scope: o: gh search repos failed"
check "topic failure: the board is unavailable" has "$C" "board unavailable"
check "topic failure: no board line leaks" lacks "$C" "o/app#12"
check "topic failure: chief.md is still there" has "$C" "CHIEF-MARKER first line"
check "topic failure: the reason reaches stderr" has "$ERR" "gh search repos failed"
rm -f "$GH_DIR/o.repos.fail"
SECONDS=0
GH_SLEEP_HEAD=300 run_hook "$CHIEF" "$(start_input startup chief)" TEAM_CHIEF_HOOK_DEADLINE=5
C="$(ctx)"
check "topic deadline: a head lookup that would run for minutes is killed at the deadline" test "$SECONDS" -lt 120
check "topic deadline: the heads section is still emitted" has "$C" "default branch heads"
check "topic deadline: a head cut by the deadline says unavailable" has "$C" "unavailable ("
check "topic deadline: chief.md is still there" has "$C" "CHIEF-MARKER first line"
printf '%s' '[{"fullName":"o/app","isArchived":false}]' >"$GH_DIR/o.repos.json"
start="$(date +%s)"
GH_SLEEP=10 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "topic timeout: returns within the 4 second bound" test "$(($(date +%s) - start))" -lt 10
check "topic timeout: says the search timed out" has "$C" "timed out after 4s"
check "topic timeout: exits 0" eq "$RC" 0
write_cfg "$CFG"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "topic unset: no scope lines" lacks "$C" "scope topic"
check "topic unset: no repo search" eq "$(grep -c '^search repos' "$GH_LOG" || true)" 0

echo "-- chief hook: team config problems"
mv "$TEAM_CONFIG_DIR/config.json" "$TEAM_CONFIG_DIR/config.json.off"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "missing config says so" has "$C" "team config is missing"
check "missing config names examples/team/" has "$C" "examples/team/"
check "missing config exits 0" eq "$RC" 0
check "missing config output is valid JSON" valid_session_start
check "missing config makes no gh call" eq "$(wc -l <"$GH_LOG" | tr -d ' ')" 0
mv "$TEAM_CONFIG_DIR/config.json.off" "$TEAM_CONFIG_DIR/config.json"
write_cfg '{"owners":["o"],"allow_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine","surprise":1}'
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "invalid config says so" has "$C" "team config is invalid"
check "invalid config names the key" has "$C" "surprise"
check "invalid config exits 0" eq "$RC" 0
write_cfg "$CFG"
mv "$HOME/.local/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "missing lib is reported" has "$C" "team-lib.sh"
check "missing lib exits 0" eq "$RC" 0
check "missing lib output is valid JSON" valid_session_start
mv "$HOME/.local/bin/team-lib.sh.off" "$HOME/.local/bin/team-lib.sh"

echo "-- budget hook"
WT="$TMP/wt"
git init -q "$WT"
mkdir -p "$WT/sub/dir"
IO="$TMP/io"
TR="$TMP/transcript.jsonl"
write_cfg "$CFG"

transcript() {
  local file="$1" input="$2" read="$3" create="$4"
  {
    printf '%s\n' '{"type":"user","message":{"role":"user","content":"start"}}'
    jq -nc --argjson i "$input" --argjson r "$read" --argjson c "$create" \
      '{type:"assistant",message:{role:"assistant",usage:{input_tokens:$i,cache_read_input_tokens:$r,cache_creation_input_tokens:$c,output_tokens:9}}}'
    printf '%s\n' '{"type":"user","message":{"role":"user","content":[{"type":"tool_result"}]}}'
  } >"$file"
}
budget_input() {
  jq -nc --arg t "$1" --arg d "${2:-$WT}" \
    '{hook_event_name:"PostToolUse",session_id:"s1",transcript_path:$t,cwd:$d,tool_name:"Bash",tool_input:{command:"ls"}}'
}
warned() { jq -e '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | type == "string")' <<<"$OUT" >/dev/null; }
reset_marker() { rm -f "$IO/budget-warned"; }

transcript "$TR" 1000 100000 19000
reset_marker
run_hook "$BUDGET" "$(budget_input "$TR")"
check "silent without DNW_TEAM_ROLE" eq "$OUT" ""
check "silent without role exits 0" eq "$RC" 0
check "silent without role writes no stderr" eq "$ERR" ""
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=chief
check "silent for another role" eq "$OUT" ""

transcript "$TR" 1000 90000 9000
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "silent at 50% of the window" eq "$OUT" ""
check "under-budget run exits 0" eq "$RC" 0
check "under-budget run leaves no marker" test ! -e "$IO/budget-warned"

transcript "$TR" 1000 100000 19000
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "warns at exactly 60% (input + cache read + cache creation)" warned
check "warning exits 0" eq "$RC" 0
W="$(jq -r '.hookSpecificOutput.additionalContext' <<<"$OUT")"
check "warning says to write HANDOFF.md in the io dir" has "$W" "$IO/HANDOFF.md"
check "warning says to write the handoff result in the io dir" has "$W" "$IO/result.json"
check "warning never names .claude/" lacks "$W" ".claude/"
check "warning names the handoff status" has "$W" '"status":"handoff"'
check "warning says to commit" has "$W" "commit"
check "warning says to stop" has "$W" "stop"
check "warning forbids compacting" has "$W" "compact"
check "warning states the usage" has "$W" "120000"
check "marker written in the io dir" test -f "$IO/budget-warned"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "second call in the same run is silent" eq "$OUT" ""
check "second call exits 0" eq "$RC" 0
transcript "$TR" 1000 150000 19000
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "still silent when usage keeps growing" eq "$OUT" ""

TR2="$TMP/transcript-resume.jsonl"
transcript "$TR2" 1000 100000 19000
run_hook "$BUDGET" "$(budget_input "$TR2")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "a resumed run in the same worktree warns again" warned

reset_marker
transcript "$TR" 1000 100000 18999
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "silent one token under the threshold" eq "$OUT" ""
transcript "$TR" 1000 100000 19001
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "warns over the threshold" warned

reset_marker
run_hook "$BUDGET" "$(budget_input "$TR" "$WT/sub/dir")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "warns from a subdirectory of the worktree" warned
check "marker is in the io dir, not the worktree" test ! -e "$WT/.claude"

reset_marker
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng
check "no DNW_TEAM_IO prints nothing" eq "$OUT" ""
check "no DNW_TEAM_IO exits 0" eq "$RC" 0
check "no DNW_TEAM_IO is reported" has "$ERR" "DNW_TEAM_IO"

reset_marker
{
  jq -nc '{type:"assistant",message:{usage:{input_tokens:150000,cache_read_input_tokens:0,cache_creation_input_tokens:0}}}'
  jq -nc '{type:"assistant",message:{usage:{input_tokens:1000,cache_read_input_tokens:2000,cache_creation_input_tokens:0}}}'
  printf '%s\n' '{"type":"user","message":{"role":"user","content":"tool result"}}'
} >"$TR"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "only the last assistant message counts" eq "$OUT" ""
{
  printf '%s\n' '{"partial":'
  jq -nc '{type:"assistant",message:{usage:{input_tokens:1,cache_read_input_tokens:130000,cache_creation_input_tokens:0}}}'
  printf '%s' '{"type":"assistant","message":{"usa'
} >"$TR"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "a half-written trailing line is skipped" warned
reset_marker
{
  jq -nc '{type:"assistant",isSidechain:true,message:{usage:{input_tokens:1,cache_read_input_tokens:190000,cache_creation_input_tokens:0}}}'
  jq -nc '{type:"assistant",message:{usage:{input_tokens:1,cache_read_input_tokens:2000,cache_creation_input_tokens:0}}}'
} >"$TR"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "sidechain usage is ignored" eq "$OUT" ""
jq -nc '{type:"assistant",message:{usage:{input_tokens:1,cache_read_input_tokens:130000}}}' >"$TR"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "missing usage fields count as zero" warned

echo "-- budget hook: config drives the threshold"
reset_marker
write_cfg "$(jq -c '.handoff_ratio = 0.5 | .context_window_tokens = 100000' <<<"$CFG")"
transcript "$TR" 1000 40000 9000
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "custom ratio and window warn at 50000/100000" warned
reset_marker
transcript "$TR" 1000 40000 8999
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "custom ratio and window stay silent just under" eq "$OUT" ""
reset_marker
write_cfg "$CFG"
transcript "$TR" 1000 40000 9000
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "default ratio and window ignore 25%" eq "$OUT" ""

echo "-- budget hook: failures stay silent and exit 0"
reset_marker
transcript "$TR" 1000 100000 19000
run_hook "$BUDGET" "$(budget_input "$TMP/no-such-transcript.jsonl")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "unreadable transcript prints nothing" eq "$OUT" ""
check "unreadable transcript exits 0" eq "$RC" 0
check "unreadable transcript is one stderr line" eq "$(printf '%s\n' "$ERR" | grep -c .)" 1
run_hook "$BUDGET" "$(jq -nc --arg d "$WT" '{cwd:$d}')" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "no transcript_path prints nothing" eq "$OUT" ""
check "no transcript_path exits 0" eq "$RC" 0
check "no transcript_path is reported" has "$ERR" "transcript_path"
: >"$TR"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "transcript with no usage prints nothing" eq "$OUT" ""
check "transcript with no usage exits 0" eq "$RC" 0
check "transcript with no usage is reported" has "$ERR" "usage"
transcript "$TR" 1000 100000 19000
run_hook "$BUDGET" "garbage" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "garbage input prints nothing" eq "$OUT" ""
check "garbage input exits 0" eq "$RC" 0
check "garbage input is reported" has "$ERR" "not JSON"
mv "$TEAM_CONFIG_DIR/config.json" "$TEAM_CONFIG_DIR/config.json.off"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "missing config prints nothing" eq "$OUT" ""
check "missing config exits 0" eq "$RC" 0
check "missing config is one stderr line" eq "$(printf '%s\n' "$ERR" | grep -c .)" 1
check "missing config names the config" has "$ERR" "config"
mv "$TEAM_CONFIG_DIR/config.json.off" "$TEAM_CONFIG_DIR/config.json"
write_cfg '{"owners":[],"surprise":1}'
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "invalid config prints nothing" eq "$OUT" ""
check "invalid config exits 0" eq "$RC" 0
check "invalid config is one stderr line" eq "$(printf '%s\n' "$ERR" | grep -c .)" 1
write_cfg "$CFG"
reset_marker
mv "$HOME/.local/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh.off"
run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
check "missing lib prints nothing" eq "$OUT" ""
check "missing lib exits 0" eq "$RC" 0
check "missing lib is reported" has "$ERR" "team-lib.sh"
mv "$HOME/.local/bin/team-lib.sh.off" "$HOME/.local/bin/team-lib.sh"
if [ "$(id -u)" -ne 0 ]; then
  reset_marker
  chmod 0 "$IO"
  run_hook "$BUDGET" "$(budget_input "$TR")" DNW_TEAM_ROLE=eng DNW_TEAM_IO="$IO"
  chmod 755 "$IO"
  check "unwritable marker dir still warns" warned
  check "unwritable marker dir exits 0" eq "$RC" 0
  check "unwritable marker dir is reported" has "$ERR" "marker"
fi

echo "-- chief hook: team labels"
write_cfg "$CFG"
LABELS_DIR="$TEAM_STATE_DIR/labels"
reset_labels() { rm -rf "$LABELS_DIR"; : >"$GH_LOG"; }
label_calls() { grep -c "^label $1" "$GH_LOG" || true; }
created() { grep "^label create" "$GH_LOG" | grep -c -- " -R $1 " || true; }
printf '%s' '[{"name":"Ready"},{"name":"question"},{"name":"needs-human"},{"name":"claimed:eng"},{"name":"epic"},{"name":"bug"}]' >"$GH_DIR/labels.o__app.json"
printf '%s' '[{"name":"ready"}]' >"$GH_DIR/labels.o__api.json"
reset_labels
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: hook still emits session JSON" valid_session_start
check "labels: hook exits 0" eq "$RC" 0
check "labels: a repo with every label gets no create" eq "$(created o/app)" 0
check "labels: a case-different existing label counts as present" bash -c '! grep -q "^label create ready -R o/app" "$1"' _ "$GH_LOG"
check "labels: a repo with ready gets the other four" eq "$(created o/api)" 4
check "labels: ready is not recreated where it exists" bash -c '! grep -q "^label create ready -R o/api" "$1"' _ "$GH_LOG"
check "labels: a repo with none gets all five" eq "$(created o/web)" 5
check "labels: the engine repo is not touched" bash -c '! grep -q -- "-R o/engine" "$1"' _ "$GH_LOG"
check "labels: a denied repo is not touched" bash -c '! grep -q -- "-R o/secrets" "$1"' _ "$GH_LOG"
check "labels: no create call carries --force" bash -c '! grep "^label create" "$1" | grep -q -- "--force"' _ "$GH_LOG"
check "labels: epic created with the table colour and description" grep -q "^label create epic -R o/web --color 5319e7 --description Cross-repo work grouped" "$GH_LOG"
check "labels: ready created with the table colour" grep -q "^label create ready -R o/web --color 0e8a16" "$GH_LOG"
check "labels: nothing wrong means no could-not line" lacks "$C" "could not ensure"
check "labels: the context has a labels section" has "$C" "=== labels ==="
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
check "labels: a second run inside 24h makes no label call" eq "$(label_calls '')" 0
touch -t 202001010000 "$LABELS_DIR/o__api.stamp"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
check "labels: an expired stamp rechecks that repo" eq "$(label_calls 'list')" 1
check "labels: only the expired repo is listed" grep -q -- "^label list -R o/api" "$GH_LOG"
check "labels: a complete repo is not created again" eq "$(label_calls 'create')" 4
reset_labels
: >"$GH_DIR/labels.o__web.fail"
: >"$GH_DIR/labelcreate.o__db.epic.fail"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: failure still emits session JSON" valid_session_start
check "labels: failure still exits 0" eq "$RC" 0
check "labels: a list failure names the repo" has "$C" "could not ensure labels in o/web"
check "labels: a list failure carries the reason" has "$C" "HTTP 500 listing labels"
check "labels: a create failure names repo and label" has "$C" "could not ensure label epic in o/db"
check "labels: a create failure carries the reason" has "$C" "HTTP 403 creating epic"
check "labels: a failure leaves the board" has "$C" "=== board ==="
check "labels: no stamp for a list failure" test ! -e "$LABELS_DIR/o__web.stamp"
check "labels: no stamp for a create failure" test ! -e "$LABELS_DIR/o__db.stamp"
check "labels: a good repo is stamped" test -e "$LABELS_DIR/o__api.stamp"
check "labels: the other labels of the failed repo are still attempted" eq "$(created o/db)" 5
rm -f "$GH_DIR/labels.o__web.fail" "$GH_DIR/labelcreate.o__db.epic.fail"
: >"$GH_LOG"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: failed repos are retried on the next run" eq "$(label_calls 'list')" 2
check "labels: cleared failures leave no could-not line" lacks "$C" "could not ensure"
reset_labels
mv "$GH_DIR/list.o.json" "$GH_DIR/list.o.json.off"
run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: a repo enumeration failure is named with its pattern" has "$C" "could not ensure labels in o/*"
check "labels: an enumeration failure still emits context" valid_session_start
mv "$GH_DIR/list.o.json.off" "$GH_DIR/list.o.json"
reset_labels
GH_FAIL=1 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: a dead gh makes no label call" eq "$(label_calls '')" 0
check "labels: a dead gh says labels were not checked" has "$C" "not checked"
reset_labels
SECONDS=0
GH_SLEEP_LABEL=3 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: slow label calls leave the hook under its 15s timeout" test "$SECONDS" -lt 12
check "labels: slow label calls still emit session JSON" valid_session_start
check "labels: slow label calls keep the config section" has "$C" "owners: o"
check "labels: slow label calls keep the board" has "$C" "=== board ==="
check "labels: slow label calls keep the verify section" has "$C" "=== verify coverage ==="
check "labels: repos not done in budget say so" has "$C" "labels not checked this run"
check "labels: a budget cut is never reported as a missing label" lacks "$C" "could not ensure"
check "labels: the labels section is capped" test "$(printf '%s\n' "$C" | sed -n '/=== labels/,/=== verify/p' | wc -l)" -le 14
check "labels: unfinished repos are not stamped" test ! -e "$LABELS_DIR/o__web.stamp"
reset_labels
SECONDS=0
GH_SLEEP_LIST=10 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "labels: a slow repo enumeration is cut at the budget, not 30s" test "$SECONDS" -lt 14
check "labels: a slow repo enumeration still emits the board" has "$C" "=== board ==="
check "labels: a slow repo enumeration is reported" has "$C" "could not ensure labels in o/*"
CFG3='{"owners":["o"],"allow_repos":["o/*","p/*","q/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine","concurrency":2,"memory_index":"~/mem/MEMORY.md","daily_log":"~/kb/daily-log.md"}'
printf '%s' '[]' >"$GH_DIR/list.p.json"
printf '%s' '[]' >"$GH_DIR/list.q.json"
write_cfg "$CFG3"
reset_labels
SECONDS=0
GH_SLEEP_LIST=3 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "deadline: three slow wildcard owners stay under the 15s SessionStart timeout" test "$SECONDS" -lt 14
check "deadline: slow wildcard owners still emit session JSON" valid_session_start
check "deadline: slow wildcard owners keep chief.md" has "$C" "CHIEF-MARKER first line"
check "deadline: slow wildcard owners keep the board" has "$C" "=== board ==="
check "deadline: a spent budget is named" has "$C" "time budget spent"
reset_labels
SECONDS=0
GH_SLEEP=3 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "deadline: every gh call slow stays under the 15s timeout" test "$SECONDS" -lt 14
check "deadline: every gh call slow still emits session JSON" valid_session_start
check "deadline: every gh call slow keeps the config section" has "$C" "owners: o"
check "deadline: every gh call slow keeps chief.md" has "$C" "CHIEF-MARKER first line"
SECONDS=0
GH_SLEEP=3 run_hook "$CHIEF" "$(start_input startup chief)" TEAM_CHIEF_HOOK_DEADLINE=4
check "deadline: TEAM_CHIEF_HOOK_DEADLINE shortens the budget" test "$SECONDS" -lt 11
write_cfg "$CFG"
reset_labels

echo "-- chief hook: knowledge probe under the deadline"
python3 - "$TMP/hang.port" <<'PY' &
import socket, sys, time
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(16)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
conns = []
while True:
    conns.append(s.accept()[0])
PY
HANG_PID=$!
until [ -s "$TMP/hang.port" ]; do sleep 0.1; done
write_cfg "$(jq -c --arg n notes-search '. + {knowledge: {search_mcp: $n}}' <<<"$CFG")"
printf '%s\n' "{\"mcpServers\":{\"notes-search\":{\"type\":\"http\",\"url\":\"http://127.0.0.1:$(cat "$TMP/hang.port")/mcp\"}}}" >"$HOME/.claude.json"
reset_labels
SECONDS=0
GH_SLEEP=3 run_hook "$CHIEF" "$(start_input startup chief)"
C="$(ctx)"
check "knowledge deadline: a hung search server with slow gh stays under 14s" test "$SECONDS" -lt 14
check "knowledge deadline: a hung search server still emits session JSON" valid_session_start
check "knowledge deadline: a hung search server keeps chief.md" has "$C" "CHIEF-MARKER first line"
check "knowledge deadline: the search line is present" has "$C" "search: notes-search"
run_hook "$CHIEF" "$(start_input startup chief)" TEAM_CHIEF_HOOK_DEADLINE=0
C="$(ctx)"
check "knowledge deadline: no time left skips the probe" has "$C" "search: notes-search not checked this run (time budget spent)"
check "knowledge deadline: the skip still emits chief.md" has "$C" "CHIEF-MARKER first line"
kill "$HANG_PID" 2>/dev/null || :
wait "$HANG_PID" 2>/dev/null || :
rm -f "$HOME/.claude.json"
write_cfg "$CFG"
reset_labels

echo "-- settings example wiring"
check "settings example still parses" jqt . "$EXAMPLE"
check "SessionStart runs team-chief-context.sh with matcher startup|clear|compact" jqt \
  '[.hooks.SessionStart[] | select(.matcher == "startup|clear|compact") | .hooks[] | select(.type == "command" and (.command | test("team-chief-context\\.sh")))] | length == 1' "$EXAMPLE"
check "chief hook command is bash ~/.claude/hooks/team-chief-context.sh" jqt \
  '[.hooks.SessionStart[].hooks[] | select(.command | test("team-chief-context\\.sh")) | .command] == ["bash ~/.claude/hooks/team-chief-context.sh"]' "$EXAMPLE"
check "chief hook has a timeout covering the 4s board query" jqt \
  '[.hooks.SessionStart[].hooks[] | select(.command | test("team-chief-context\\.sh")) | .timeout] | .[0] >= 10' "$EXAMPLE"
check "chief hook is wired exactly once" jqt \
  '[.hooks[][].hooks[] | select(.command | test("team-chief-context\\.sh"))] | length == 1' "$EXAMPLE"
check "no entry runs team-context-budget.sh" jqt \
  '[.hooks[][].hooks[] | select(.command | test("team-context-budget"))] | length == 0' "$EXAMPLE"
check "existing SessionStart hooks stay wired" jqt \
  '[.hooks.SessionStart[].hooks[].command | select(test("session-context\\.sh|compact-reinject\\.sh|auto-ff-pull\\.sh|precommit-install\\.sh"))] | length == 4' "$EXAMPLE"

echo "-- session-context skips team roles"
SESSION_CTX="$REPO/claude/hooks/session-context.sh"
mkdir -p "$HOME/Github/personal-kb"
sc_run() { printf '{"cwd":"%s"}' "$TMP" | env "$@" bash "$SESSION_CTX" 2>/dev/null; }
sc_status() { printf '{"cwd":"%s"}' "$TMP" | env "$@" bash "$SESSION_CTX" >/dev/null 2>&1 && echo 0 || echo 1; }
check "eng role prints nothing" eq "$(sc_run DNW_TEAM_ROLE=eng)" ""
check "eng role exits 0" eq "$(sc_status DNW_TEAM_ROLE=eng)" "0"
check "designer role prints nothing" eq "$(sc_run DNW_TEAM_ROLE=designer)" ""
check "designer role exits 0" eq "$(sc_status DNW_TEAM_ROLE=designer)" "0"
check "chief role still injects" has "$(sc_run DNW_TEAM_ROLE=chief)" "Session started"
check "unset role still injects" has "$(sc_run)" "Session started"

echo "-- hook files"
check "chief hook uses #!/bin/bash" eq "$(head -n 1 "$CHIEF")" "#!/bin/bash"
check "budget hook uses #!/bin/bash" eq "$(head -n 1 "$BUDGET")" "#!/bin/bash"
check "chief hook is executable" test -x "$CHIEF"
check "budget hook is executable" test -x "$BUDGET"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
