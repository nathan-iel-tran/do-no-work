#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATUS="$REPO/bin/team-status"
. "$REPO/tests/stub_lib.sh"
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
matches() { printf '%s\n' "$1" | grep -Eq -- "$2"; }

TMP="$(mktemp -d)"
BG=""
cleanup() {
  local p
  for p in $BG; do
    kill "$p" 2>/dev/null || true
    wait "$p" 2>/dev/null || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME"

FAKES="$TMP/fakes"
export FAKE_INVOKED="$TMP/invoked"
mkdir -p "$FAKES"
for tool in gh claude; do
  stub_install "$FAKES" "$tool" <<'FAKE'
#!/bin/bash
echo "${0##*/} $*" >>"$FAKE_INVOKED"
exit 99
FAKE
done
export PATH="$FAKES:$PATH"

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

ago() { jq -rn --argjson t "$(($(date +%s) - $1))" '$t | todate'; }

RUNS="$TEAM_STATE_DIR/runs"
rec() {
  mkdir -p "$RUNS"
  printf '%s\n' "$2" >"$RUNS/$1.json"
}
line_of() { printf '%s\n' "$OUT" | grep -F -- "$1" | head -n 1; }
order_of() { printf '%s\n' "$OUT" | grep -E '^(running|question|answered|handoff|blocked|failed|pr) ' | awk '{print $1}' | paste -sd' ' -; }

echo "-- missing state dir"
run /bin/bash "$STATUS"
check "missing state dir exits 2" eq "$RC" 2
check "missing state dir names the path" has "$ERR" "$TEAM_STATE_DIR"
check "missing state dir creates nothing" test ! -e "$TEAM_STATE_DIR"
run /bin/bash "$STATUS" --json
check "missing state dir exits 2 with --json" eq "$RC" 2

echo "-- state dir with no runs"
mkdir -p "$TEAM_STATE_DIR"
run /bin/bash "$STATUS"
check "empty state exits 0" eq "$RC" 0
check "empty state says no runs" has "$OUT" "no runs"
run /bin/bash "$STATUS" --json
check "empty state --json is an empty array" eq "$OUT" "[]"

echo "-- fixtures"
sleep 120 &
LIVE_PID=$!
BG="$LIVE_PID"
true &
DEAD_PID=$!
wait "$DEAD_PID"

rec o__r__12 "$(jq -nc --arg s "$(ago 7200)" '{repo:"o/r",issue:12,status:"running",runs:2,started:$s,ended:null,pr:"",reason:"",worktree:"/w/12"}')"
printf '%s\n' "$LIVE_PID" >"$RUNS/o__r__12.pid"
printf 'first line\nworking on the tests\n' >"$RUNS/o__r__12.log"

rec o__r__13 "$(jq -nc --arg s "$(ago 600)" '{repo:"o/r",issue:13,status:"running",role:"design",runs:1,started:$s,ended:null,pr:"",reason:"",worktree:"/w/13"}')"
printf '%s\n' "$DEAD_PID" >"$RUNS/o__r__13.pid"
printf 'last words\n' >"$RUNS/o__r__13.log"

rec o__r__14 "$(jq -nc --arg s "$(ago 5400)" --arg e "$(ago 3600)" '{repo:"o/r",issue:14,status:"handoff",runs:3,started:$s,ended:$e,pr:"",reason:"",worktree:"/w/14"}')"
rec o__r__15 "$(jq -nc --arg s "$(ago 9000)" --arg e "$(ago 8000)" '{repo:"o/r",issue:15,status:"blocked",runs:1,started:$s,ended:$e,pr:"",reason:"denied: Bash(docker:*)",worktree:"/w/15"}')"
rec o__r__16 "$(jq -nc --arg s "$(ago 90000)" --arg e "$(ago 86400)" '{repo:"o/r",issue:16,status:"failed",runs:1,started:$s,ended:$e,pr:"https://github.com/o/r/pull/9",reason:"missing lessons",worktree:"/w/16"}')"

n=1
while [ "$n" -le 12 ]; do
  secs=$((n * 1000))
  rec "o__p__$n" "$(jq -nc --argjson n "$n" --arg s "$(ago $((secs + 60)))" --arg e "$(ago "$secs")" \
    '{repo:"o/p",issue:$n,status:"pr",runs:1,started:$s,ended:$e,pr:"https://github.com/o/p/pull/\($n)",reason:"",worktree:"/w/p\($n)"}')"
  n=$((n + 1))
done

mkdir -p "$TEAM_STATE_DIR/librarian"
printf '%s\n' '{"added":1,"merged":0,"stale":0}' >"$TEAM_STATE_DIR/librarian/2026-12-14.json"
printf '%s\n' '{"added":4,"merged":2,"stale":3,"note":"night ok"}' >"$TEAM_STATE_DIR/librarian/2026-12-15.json"

snapshot() { (cd "$TEAM_STATE_DIR" && find . | sort && find . -type f | sort | xargs cat | cksum); }
BEFORE="$(snapshot)"

echo "-- ordering and defaults"
run /bin/bash "$STATUS"
check "mixed state exits 0" eq "$RC" 0
check "groups in order: running, handoff, blocked, failed, then pr" \
  eq "$(order_of)" "running running handoff blocked failed pr pr pr pr pr pr pr pr pr pr"
check "newest running run first" matches "$(printf '%s\n' "$OUT" | grep -E '^running ' | head -n 1)" 'o/r#13 '
check "pr list is newest first" matches "$(printf '%s\n' "$OUT" | grep -E '^pr ' | head -n 1)" 'o/p#1 '
check "only the last 10 pr runs are listed" eq "$(printf '%s\n' "$OUT" | grep -c '^pr ')" 10
check "the oldest two pr runs are left out" lacks "$OUT" "o/p#12"
check "no questions summary when no run asked" lacks "$OUT" "open,"
check "no questions= marker when no run asked" lacks "$OUT" "questions="

echo "-- line format"
check "running line: status, ref, runs, age, last log line" \
  matches "$(line_of 'o/r#12')" '^running +o/r#12 +runs=2 +2h +working on the tests$'
check "live running line has no pid warning" lacks "$(line_of 'o/r#12')" "pid gone"
check "running line with a dead pid says so" matches "$(line_of 'o/r#13')" '^running +o/r#13 +role=design runs=1 +10m +\(pid gone\) last words$'
check "eng run shows no role tag" lacks "$(line_of 'o/r#12')" "role="
check "handoff line" matches "$(line_of 'o/r#14')" '^handoff +o/r#14 +runs=3 +1h$'
check "blocked line carries the reason" matches "$(line_of 'o/r#15')" '^blocked +o/r#15 +runs=1 +2h +denied: Bash\(docker:\*\)$'
check "failed line carries reason then PR" \
  matches "$(line_of 'o/r#16')" '^failed +o/r#16 +runs=1 +1d +missing lessons https://github.com/o/r/pull/9$'
check "pr line carries the PR url" matches "$(line_of 'o/p#1 ')" '^pr +o/p#1 +runs=1 +16m +https://github.com/o/p/pull/1$'

echo "-- librarian night"
check "last librarian night is listed with its fields" \
  matches "$OUT" '^librarian +2026-12-15 +added=4 merged=2 stale=3 note=night ok$'
check "older librarian night is not listed" lacks "$OUT" "2026-12-14"

echo "-- --all"
run /bin/bash "$STATUS" --all
check "--all lists every pr run" eq "$(printf '%s\n' "$OUT" | grep -c '^pr ')" 12
check "--all keeps the order" eq "$(order_of)" "running running handoff blocked failed pr pr pr pr pr pr pr pr pr pr pr pr"

echo "-- --json"
run /bin/bash "$STATUS" --json
check "--json exits 0" eq "$RC" 0
check "--json is an array of 15 records" jqt 'type == "array" and length == 15' <<<"$OUT"
check "--json records have a boolean alive" jqt 'all(.[]; .alive | type == "boolean")' <<<"$OUT"
check "--json alive is true only for the live pid" \
  jqt '[.[] | select(.alive) | .issue] == [12]' <<<"$OUT"
check "--json keeps record fields" jqt '.[] | select(.issue == 16) | .reason == "missing lessons" and .pr == "https://github.com/o/r/pull/9"' <<<"$OUT"
check "--json uses the same order" \
  eq "$(jq -r '[.[].status] | join(" ")' <<<"$OUT")" "running running handoff blocked failed pr pr pr pr pr pr pr pr pr pr"
check "--json leaks no internal fields" jqt 'all(.[]; keys | all(.[]; startswith("_") | not))' <<<"$OUT"
run /bin/bash "$STATUS" --json --all
check "--json --all lists every record" jqt 'length == 17' <<<"$OUT"

echo "-- read only and zero tokens"
check "state dir is unchanged by every invocation" eq "$(snapshot)" "$BEFORE"
check "gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
check "works without any team config" test ! -e "$TEAM_CONFIG_DIR"

echo "-- terminal escapes in records and logs"
rec o__e__1 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/e",issue:1,status:"failed",runs:1,started:$s,ended:$e,pr:"",reason:"bad \u001b[31mred\u001b[0m\ttab",worktree:"/w/e"}')"
run /bin/bash "$STATUS"
check "control characters in a reason are flattened" matches "$(line_of 'o/e#1')" '^failed +o/e#1 +runs=1 +[0-9]+s +bad .\[31mred.\[0m tab$'
check "no escape byte reaches the terminal" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
printf 'x\033[2Jy\n' >"$RUNS/o__r__13.log"
run /bin/bash "$STATUS"
check "control characters in a log line are flattened" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
{
  printf 'z%.0s' $(seq 1 400)
  printf '\n'
} >"$RUNS/o__r__13.log"
run /bin/bash "$STATUS"
check "a long log line is clipped" matches "$(line_of 'o/r#13')" '^running +o/r#13 +role=design runs=1 +[0-9]+m +\(pid gone\) z{1,150}$'

echo "-- unreadable record"
printf '{"repo": ' >"$RUNS/o__bad__1.json"
run /bin/bash "$STATUS"
check "corrupt record exits 1" eq "$RC" 1
check "corrupt record is named" has "$ERR" "o__bad__1.json"
check "other records are still listed" has "$OUT" "o/r#12"
run /bin/bash "$STATUS" --json
check "corrupt record exits 1 with --json" eq "$RC" 1
check "--json still prints the good records" jqt 'type == "array" and length > 10' <<<"$OUT"
printf '%s\n' '[1]' >"$RUNS/o__bad__1.json"
run /bin/bash "$STATUS"
check "a non-object record exits 1" eq "$RC" 1
rm -f "$RUNS/o__bad__1.json"

echo "-- state directory resolution"
mkdir -p "$HOME/.local/state/do-no-work/team/runs"
printf '%s\n' '{"repo":"o/h","issue":1,"status":"handoff","runs":1}' >"$HOME/.local/state/do-no-work/team/runs/o__h__1.json"
OUT="$(env -u TEAM_STATE_DIR /bin/bash "$STATUS")"
check "falls back to the default state path under HOME" has "$OUT" "o/h#1"
mkdir -p "$TMP/xdg-state/do-no-work/team/runs"
printf '%s\n' '{"repo":"o/x","issue":2,"status":"blocked","runs":1,"reason":"r"}' >"$TMP/xdg-state/do-no-work/team/runs/o__x__2.json"
OUT="$(env -u TEAM_STATE_DIR XDG_STATE_HOME="$TMP/xdg-state" /bin/bash "$STATUS")"
check "honours XDG_STATE_HOME" has "$OUT" "o/x#2"
check "XDG_STATE_HOME wins over the HOME default" lacks "$OUT" "o/h#1"
rec o__n__1 '{"repo":"o/n","issue":1,"status":"handoff","runs":1}'
run /bin/bash "$STATUS"
check "records without timestamps show an unknown age" matches "$(line_of 'o/n#1')" '^handoff +o/n#1 +runs=1 +\?$'

echo "-- questions"
SAVED_STATE="$TEAM_STATE_DIR"
export TEAM_STATE_DIR="$TMP/qstate"
RUNS="$TEAM_STATE_DIR/runs"
mkdir -p "$RUNS"
rec o__q__1 "$(jq -nc --arg s "$(ago 600)" --arg e "$(ago 300)" '{repo:"o/q",issue:1,status:"question",runs:2,questions:2,question:"Keep the old column order?",started:$s,ended:$e,pr:"",reason:"",worktree:"/w/q1"}')"
rec o__q__2 "$(jq -nc --arg s "$(ago 900)" --arg e "$(ago 800)" '{repo:"o/q",issue:2,status:"handoff",runs:1,started:$s,ended:$e,pr:"",reason:"",worktree:"/w/q2"}')"
rec o__q__3 "$(jq -nc --arg s "$(ago 60)" '{repo:"o/q",issue:3,status:"running",runs:2,questions:1,started:$s,ended:null,pr:"",reason:"",worktree:"/w/q3"}')"
rec o__q__4 "$(jq -nc --arg s "$(ago 5000)" --arg e "$(ago 4000)" '{repo:"o/q",issue:4,status:"pr",runs:3,questions:1,started:$s,ended:$e,pr:"https://github.com/o/q/pull/4",reason:"",worktree:"/w/q4"}')"
rec o__q__5 "$(jq -nc --arg s "$(ago 7000)" --arg e "$(ago 6000)" '{repo:"o/q",issue:5,status:"failed",runs:1,started:$s,ended:$e,pr:"",reason:"timeout",worktree:"/w/q5"}')"
rec o__q__6 "$(jq -nc --arg s "$(ago 200)" --arg e "$(ago 100)" '{repo:"o/q",issue:6,status:"question",runs:1,questions:1,question:"bad \u001b[2Jclear",started:$s,ended:$e,pr:"",reason:"",worktree:"/w/q6"}')"
run /bin/bash "$STATUS"
check "questions: exits 0" eq "$RC" 0
check "questions: running, then question, handoff, failed, pr" eq "$(order_of)" "running question question handoff failed pr"
check "questions: the newest question first" matches "$(printf '%s\n' "$OUT" | grep -E '^question ' | head -n 1)" 'o/q#6 '
check "questions: a question line shows the count and the question" \
  matches "$(line_of 'o/q#1')" '^question +o/q#1 +runs=2 questions=2 +5m +Keep the old column order\?$'
check "questions: a running run that asked before shows the count" matches "$(line_of 'o/q#3')" '^running +o/q#3 +runs=2 questions=1 +'
check "questions: a pr run keeps the count and its PR" matches "$(line_of 'o/q#4')" '^pr +o/q#4 +runs=3 questions=1 +[0-9]+h +https://github.com/o/q/pull/4$'
check "questions: a run that never asked has no marker" matches "$(line_of 'o/q#2')" '^handoff +o/q#2 +runs=1 +[0-9]+m$'
check "questions: escape bytes in a question are flattened" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
check "questions: summary counts open and asked" matches "$OUT" '^questions +2 open, 5 asked$'
check "questions: summary sits before the librarian line" eq "$(printf '%s\n' "$OUT" | grep -nE '^(questions|librarian) ' | cut -d: -f2 | cut -d' ' -f1 | paste -sd' ' -)" "questions librarian"
run /bin/bash "$STATUS" --json
check "questions: --json carries the fields" jqt '.[] | select(.issue == 1) | .questions == 2 and .question == "Keep the old column order?" and .status == "question"' <<<"$OUT"
check "questions: --json stays one array" jqt 'type == "array" and length == 6' <<<"$OUT"
check "questions: --json has no summary line" eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1
check "questions: gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
rm -f "$RUNS"/*.json
rec o__q__7 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/q",issue:7,status:"failed",runs:1,questions:2,started:$s,ended:$e,pr:"",reason:"question cap reached",worktree:"/w/q7"}')"
run /bin/bash "$STATUS"
check "questions: asked rounds on a closed-out run still count" matches "$OUT" '^questions +0 open, 2 asked$'
export TEAM_STATE_DIR="$SAVED_STATE"
RUNS="$TEAM_STATE_DIR/runs"

echo "-- chief answers"
SAVED_STATE="$TEAM_STATE_DIR"
export TEAM_STATE_DIR="$TMP/cstate"
RUNS="$TEAM_STATE_DIR/runs"
mkdir -p "$RUNS"
rec o__c__1 "$(jq -nc --arg s "$(ago 600)" --arg e "$(ago 300)" --arg a "$(ago 400)" --arg b "$(ago 350)" '{repo:"o/c",issue:1,status:"answered",runs:1,questions:2,question:"Keep the old column order?",started:$s,ended:$e,pr:"",reason:"",worktree:"/w/c1",chief_log:[{at:$a,outcome:"answered",comment:5001},{at:$b,outcome:"escalated",reason:"The owner picks."}]}')"
rec o__c__2 "$(jq -nc --arg s "$(ago 9000)" --arg e "$(ago 8000)" --arg a "$(ago 700000)" --arg b "$(ago 800000)" '{repo:"o/c",issue:2,status:"pr",runs:3,questions:2,started:$s,ended:$e,pr:"https://github.com/o/c/pull/2",reason:"",worktree:"/w/c2",chief_log:[{at:$a,outcome:"answered",comment:5002},{at:$b,outcome:"answered",comment:5003}]}')"
rec o__c__3 "$(jq -nc --arg s "$(ago 500)" --arg e "$(ago 200)" --arg a "$(ago 250)" '{repo:"o/c",issue:3,status:"question",runs:2,questions:1,question:"Which provider?",started:$s,ended:$e,pr:"",reason:"",worktree:"/w/c3",chief_log:[{at:$a,outcome:"escalated",reason:"Client decision."}]}')"
rec o__c__4 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/c",issue:4,status:"handoff",runs:1,started:$s,ended:$e,pr:"",reason:"",worktree:"/w/c4"}')"
rec o__c__5 "$(jq -nc --arg s "$(ago 800)" --arg e "$(ago 700)" --arg a "$(ago 600)" '{repo:"o/c",issue:5,status:"pr",runs:2,questions:1,started:$s,ended:$e,pr:"https://github.com/o/c/pull/5",reason:"",worktree:"/w/c5",chief_log:[{at:$a,outcome:"answered",comment:5005}]}')"
run /bin/bash "$STATUS"
check "chief: exits 0" eq "$RC" 0
check "chief: question, then answered, then handoff, then pr" eq "$(printf '%s\n' "$OUT" | grep -E '^(question|answered|handoff|pr) ' | awk '{print $1}' | paste -sd' ' -)" "question answered handoff pr pr"
check "chief: an answered run shows its question text" matches "$(line_of 'o/c#1')" '^answered +o/c#1 +runs=1 questions=2 answered=1 escalated=1 +5m +Keep the old column order\?$'
check "chief: an escalated run shows the counts" matches "$(line_of 'o/c#3')" '^question +o/c#3 +runs=2 questions=1 answered=0 escalated=1 +'
check "chief: a pr run keeps the counts" matches "$(line_of 'o/c#5')" '^pr +o/c#5 +runs=2 questions=1 answered=1 escalated=0 +'
check "chief: a run with no chief entries has no marker" matches "$(line_of 'o/c#4')" '^handoff +o/c#4 +runs=1 +[0-9]+[sm]$'
check "chief: the seven day line counts recent entries only" matches "$OUT" '^chief +2 answered, 2 escalated in the last 7 days$'
check "chief: the line sits between questions and librarian" eq "$(printf '%s\n' "$OUT" | grep -nE '^(questions|chief|librarian) ' | cut -d: -f2 | cut -d' ' -f1 | paste -sd' ' -)" "questions chief librarian"
run /bin/bash "$STATUS" --json
check "chief: --json carries chief_log" jqt '.[] | select(.issue == 1) | (.chief_log | length) == 2 and .chief_log[0].outcome == "answered" and .chief_log[0].comment == 5001 and .status == "answered"' <<<"$OUT"
check "chief: --json stays one array" jqt 'type == "array" and length == 5' <<<"$OUT"
check "chief: gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
rm -f "$RUNS"/*.json
rec o__c__6 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/c",issue:6,status:"pr",runs:1,questions:1,started:$s,ended:$e,pr:"https://github.com/o/c/pull/6",reason:"",worktree:"/w/c6"}')"
run /bin/bash "$STATUS"
check "chief: no chief line without entries" lacks "$OUT" "chief "
check "chief: no answered marker without entries" lacks "$OUT" "answered="
rm -f "$RUNS"/*.json
rec o__c__7 "$(jq -nc --arg s "$(ago 900000)" --arg e "$(ago 800000)" --arg a "$(ago 800000)" '{repo:"o/c",issue:7,status:"pr",runs:1,questions:1,started:$s,ended:$e,pr:"https://github.com/o/c/pull/7",reason:"",worktree:"/w/c7",chief_log:[{at:$a,outcome:"answered",comment:5007}]}')"
run /bin/bash "$STATUS"
check "chief: only old entries still print the line with zero counts" matches "$OUT" '^chief +0 answered, 0 escalated in the last 7 days$'
export TEAM_STATE_DIR="$SAVED_STATE"
RUNS="$TEAM_STATE_DIR/runs"

echo "-- miner run"
SAVED_STATE="$TEAM_STATE_DIR"
export TEAM_STATE_DIR="$TMP/mstate"
RUNS="$TEAM_STATE_DIR/runs"
mkdir -p "$RUNS"
run /bin/bash "$STATUS"
check "miner: no directory exits 0" eq "$RC" 0
check "miner: no record says none yet" matches "$OUT" '^miner +none yet$'
check "miner: the line follows the librarian line" eq "$(printf '%s\n' "$OUT" | grep -E '^(librarian|miner) ' | awk '{print $1}' | paste -sd' ' -)" "librarian miner"
mkdir -p "$TEAM_STATE_DIR/miner/review-eval"
printf '%s\n' '{}' >"$TEAM_STATE_DIR/miner/ledger.json"
printf '%s\n' '{"date":"2026-12-29","status":"done"}' >"$TEAM_STATE_DIR/miner/last-good.json"
printf '%s\n' '{"text":"x"}' >"$TEAM_STATE_DIR/miner/candidates.ndjson"
printf 'log\n' >"$TEAM_STATE_DIR/miner/2026-12-30.log"
run /bin/bash "$STATUS"
check "miner: helper files and logs are not runs" matches "$OUT" '^miner +none yet$'
printf '%s\n' '{"date":"2026-12-20","status":"done","window_days":7,"candidates":40,"classes":2,"filed":1,"commented":0,"dropped":1,"withheld":0,"summary":"old","finished":"2026-12-20T03:31:00Z","rates":{}}' >"$TEAM_STATE_DIR/miner/2026-12-20.json"
printf '%s\n' '{"date":"2026-12-27","status":"done","window_days":7,"candidates":153,"classes":4,"filed":3,"commented":1,"dropped":0,"withheld":2,"summary":"filed 3","finished":"2026-12-27T03:44:00Z","rates":{}}' >"$TEAM_STATE_DIR/miner/2026-12-27.json"
run /bin/bash "$STATUS"
check "miner: the newest record is listed with its counts" \
  matches "$OUT" '^miner +2026-12-27 +done +candidates=153 classes=4 filed=3 commented=1 dropped=0 withheld=2$'
check "miner: an older record is not listed" lacks "$OUT" "2026-12-20"
check "miner: a done record does not repeat its summary" lacks "$OUT" "filed 3"
check "miner: exits 0 with a good record" eq "$RC" 0
printf '%s\n' '{"date":"2026-12-28","status":"failed","summary":"gh search failed:\u001b[2J HTTP 502","candidates":0,"classes":0,"filed":0,"commented":0,"dropped":0,"withheld":0}' >"$TEAM_STATE_DIR/miner/2026-12-28.json"
run /bin/bash "$STATUS"
check "miner: a failed run shows its status and summary" matches "$OUT" '^miner +2026-12-28 +failed +candidates=0 classes=0 filed=0 commented=0 dropped=0 withheld=0 +gh search failed:.* HTTP 502$'
check "miner: escape bytes in a summary are flattened" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
check "miner: a failed run still exits 0" eq "$RC" 0
printf '%s\n' '{"date":"2026-12-28","status":"failed"}' >"$TEAM_STATE_DIR/miner/2026-12-28.json"
run /bin/bash "$STATUS"
check "miner: a record with no counts shows zeros" matches "$OUT" '^miner +2026-12-28 +failed +candidates=0 classes=0 filed=0 commented=0 dropped=0 withheld=0'
run /bin/bash "$STATUS" --json
check "miner: --json prints no miner line" eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1
printf '%s\n' '[1,2]' >"$TEAM_STATE_DIR/miner/2026-12-29.json"
run /bin/bash "$STATUS"
check "miner: an unreadable record exits 1" eq "$RC" 1
check "miner: an unreadable record is named on stderr" has "$ERR" "2026-12-29.json"
check "miner: the rest of the report still prints" matches "$OUT" '^librarian +none yet$'
check "miner: gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
export TEAM_STATE_DIR="$SAVED_STATE"
RUNS="$TEAM_STATE_DIR/runs"

echo "-- arguments"
run /bin/bash "$STATUS" --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-status"
run /bin/bash "$STATUS" -h
check "-h exits 0" eq "$RC" 0
run /bin/bash "$STATUS" --bogus
check "unknown flag exits 2" eq "$RC" 2
check "unknown flag is named" has "$ERR" "--bogus"
run /bin/bash "$STATUS" extra
check "positional argument exits 2" eq "$RC" 2

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
