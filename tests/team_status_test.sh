#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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
  cat >"$FAKES/$tool" <<'FAKE'
#!/bin/bash
echo "${0##*/} $*" >>"$FAKE_INVOKED"
exit 99
FAKE
  chmod +x "$FAKES/$tool"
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
order_of() { printf '%s\n' "$OUT" | grep -E '^(running|question|handoff|blocked|failed|pr) ' | awk '{print $1}' | paste -sd' ' -; }

echo "-- missing state dir"
run "$STATUS"
check "missing state dir exits 2" eq "$RC" 2
check "missing state dir names the path" has "$ERR" "$TEAM_STATE_DIR"
check "missing state dir creates nothing" test ! -e "$TEAM_STATE_DIR"
run "$STATUS" --json
check "missing state dir exits 2 with --json" eq "$RC" 2

echo "-- state dir with no runs"
mkdir -p "$TEAM_STATE_DIR"
run "$STATUS"
check "empty state exits 0" eq "$RC" 0
check "empty state says no runs" has "$OUT" "no runs"
run "$STATUS" --json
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

rec o__r__13 "$(jq -nc --arg s "$(ago 600)" '{repo:"o/r",issue:13,status:"running",runs:1,started:$s,ended:null,pr:"",reason:"",worktree:"/w/13"}')"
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

MINER="$TEAM_STATE_DIR/miner"
mkdir -p "$MINER"
miner_rec() {
  jq -nc --arg date "$1" --argjson merged "$2" --argjson reverted "$3" --argjson fixed "$4" \
    '{date:$date,status:"done",window_days:7,candidates:13,classes:1,filed:1,commented:0,dropped:0,withheld:0,summary:"filed 1",finished:($date + "T01:02:03Z"),rates:{window_days:7,merged:$merged,reverted:$reverted,fixed_14d:$fixed,by_repo:[{repo:"o/r",merged:$merged,reverted:$reverted,fixed_14d:$fixed}]}}' >"$MINER/$1.json"
}
miner_rec 2026-12-09 10 9 8
miner_rec 2026-12-16 40 2 3
cat >"$MINER/ledger.json" <<'EOF'
{
 "a1a1a1a1a1a1": {"url": "u1", "repo": "o/r", "instances": [], "rule": "bash: sed -i without a suffix -> breaks on BSD", "events": ["e1", "e2", "e3"], "state": "ready"},
 "b2b2b2b2b2b2": {"url": "u2", "repo": "o/r", "instances": [], "rule": "git: push to main -> bypasses review", "events": ["e1", "e2", "e3", "e4"], "state": "needs-owner"},
 "c3c3c3c3c3c3": {"url": "u3", "repo": "o/r", "instances": [], "rule": "jq: unquoted --arg -> splits on spaces", "events": ["e1", "e2"], "state": "draft"},
 "d4d4d4d4d4d4": {"url": "", "repo": "", "instances": [], "rule": "ts: any in a public type -> loses checking", "events": ["e1"], "state": "logged"},
 "e5e5e5e5e5e5": {"url": "u5", "repo": "o/r", "instances": [], "rule": "go: ignored error -> hides failures", "events": ["e1", "e2", "e3"], "state": "needs-owner"},
 "f6f6f6f6f6f6": {"url": "u6", "repo": "o/r", "instances": [], "rule": "sh: unquoted rm target -> deletes the wrong tree", "events": ["e1", "e2", "e3"], "state": "owner-held", "promoted": true, "owner_held": true}
}
EOF
printf '%s\n' '{"id":"c001"}' >"$MINER/candidates.ndjson"

snapshot() { (cd "$TEAM_STATE_DIR" && find . | sort && find . -type f | sort | xargs cat | cksum); }
BEFORE="$(snapshot)"

echo "-- ordering and defaults"
run "$STATUS"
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
check "running line with a dead pid says so" matches "$(line_of 'o/r#13')" '^running +o/r#13 +runs=1 +10m +\(pid gone\) last words$'
check "handoff line" matches "$(line_of 'o/r#14')" '^handoff +o/r#14 +runs=3 +1h$'
check "blocked line carries the reason" matches "$(line_of 'o/r#15')" '^blocked +o/r#15 +runs=1 +2h +denied: Bash\(docker:\*\)$'
check "failed line carries reason then PR" \
  matches "$(line_of 'o/r#16')" '^failed +o/r#16 +runs=1 +1d +missing lessons https://github.com/o/r/pull/9$'
check "pr line carries the PR url" matches "$(line_of 'o/p#1 ')" '^pr +o/p#1 +runs=1 +16m +https://github.com/o/p/pull/1$'

echo "-- librarian night"
check "last librarian night is listed with its fields" \
  matches "$OUT" '^librarian +2026-12-15 +added=4 merged=2 stale=3 note=night ok$'
check "older librarian night is not listed" lacks "$OUT" "2026-12-14"

echo "-- miner line and trust numbers"
check "miner line shows the newest record's scalar fields" \
  matches "$OUT" '^miner +2026-12-16 +status=done window_days=7 candidates=13 classes=1 filed=1 commented=0 dropped=0 withheld=0 summary=filed 1 finished=2026-12-16T01:02:03Z$'
check "the rates object is not printed on the miner line" lacks "$(printf '%s\n' "$OUT" | grep '^miner ')" "rates"
check "older miner records are not listed" lacks "$OUT" "2026-12-09"
check "ledger.json and the candidate cache are not mistaken for a record" lacks "$OUT" "a1a1a1a1a1a1"
check "trust line shows revert and fixed-within-14-days rates" \
  matches "$OUT" '^trust  7d  revert rate 2/40 \(5\.0%\)  fixed within 14d 3/40 \(7\.5%\)$'
check "trust line follows the miner line" eq "$(printf '%s\n' "$OUT" | grep -nE '^(librarian|miner|trust) ' | cut -d: -f2 | cut -d' ' -f1 | paste -sd' ' -)" "librarian miner trust"

echo "-- miner tally"
check "the tally header counts the classes by state" matches "$OUT" '^tally  6 classes: 2 needs-owner, 1 held by owner, 1 draft, 1 ready, 1 logged$'
check "tally rows list needs-owner first, then held by owner, draft, ready, logged, the larger count first" eq "$(printf '%s\n' "$OUT" | grep -E '^  (needs-owner|held by owner|draft|ready|logged) ' | sed -E 's/^  (needs-owner|held by owner|draft|ready|logged) +([0-9]+) .*/\1:\2/' | paste -sd' ' -)" "needs-owner:4 needs-owner:3 held by owner:3 draft:2 ready:3 logged:1"
check "a held row says held by owner and shows its rule" matches "$OUT" '^  held by owner +3  sh: unquoted rm target -> deletes the wrong tree$'
check "a tally row shows the rule" matches "$OUT" '^  ready +3  bash: sed -i without a suffix -> breaks on BSD$'
check "the tally follows the trust line" eq "$(printf '%s\n' "$OUT" | grep -nE '^(trust|tally) ' | cut -d: -f2 | cut -d' ' -f1 | paste -sd' ' -)" "trust tally"
check "the tally is read only" eq "$(snapshot)" "$BEFORE"

echo "-- --all"
run "$STATUS" --all
check "--all lists every pr run" eq "$(printf '%s\n' "$OUT" | grep -c '^pr ')" 12
check "--all keeps the order" eq "$(order_of)" "running running handoff blocked failed pr pr pr pr pr pr pr pr pr pr pr pr"

echo "-- --json"
run "$STATUS" --json
check "--json exits 0" eq "$RC" 0
check "--json is an array of 15 records" jqt 'type == "array" and length == 15' <<<"$OUT"
check "--json records have a boolean alive" jqt 'all(.[]; .alive | type == "boolean")' <<<"$OUT"
check "--json alive is true only for the live pid" \
  jqt '[.[] | select(.alive) | .issue] == [12]' <<<"$OUT"
check "--json keeps record fields" jqt '.[] | select(.issue == 16) | .reason == "missing lessons" and .pr == "https://github.com/o/r/pull/9"' <<<"$OUT"
check "--json uses the same order" \
  eq "$(jq -r '[.[].status] | join(" ")' <<<"$OUT")" "running running handoff blocked failed pr pr pr pr pr pr pr pr pr pr"
check "--json leaks no internal fields" jqt 'all(.[]; keys | all(.[]; startswith("_") | not))' <<<"$OUT"
run "$STATUS" --json --all
check "--json --all lists every record" jqt 'length == 17' <<<"$OUT"

echo "-- read only and zero tokens"
check "state dir is unchanged by every invocation" eq "$(snapshot)" "$BEFORE"
check "gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
check "works without any team config" test ! -e "$TEAM_CONFIG_DIR"

echo "-- terminal escapes in records and logs"
rec o__e__1 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/e",issue:1,status:"failed",runs:1,started:$s,ended:$e,pr:"",reason:"bad \u001b[31mred\u001b[0m\ttab",worktree:"/w/e"}')"
run "$STATUS"
check "control characters in a reason are flattened" matches "$(line_of 'o/e#1')" '^failed +o/e#1 +runs=1 +[0-9]+s +bad .\[31mred.\[0m tab$'
check "no escape byte reaches the terminal" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
printf 'x\033[2Jy\n' >"$RUNS/o__r__13.log"
run "$STATUS"
check "control characters in a log line are flattened" eq "$(printf '%s' "$OUT" | tr -cd '\033' | wc -c | tr -d ' ')" 0
{
  printf 'z%.0s' $(seq 1 400)
  printf '\n'
} >"$RUNS/o__r__13.log"
run "$STATUS"
check "a long log line is clipped" matches "$(line_of 'o/r#13')" '^running +o/r#13 +runs=1 +[0-9]+m +\(pid gone\) z{1,150}$'

echo "-- unreadable record"
printf '{"repo": ' >"$RUNS/o__bad__1.json"
run "$STATUS"
check "corrupt record exits 1" eq "$RC" 1
check "corrupt record is named" has "$ERR" "o__bad__1.json"
check "other records are still listed" has "$OUT" "o/r#12"
run "$STATUS" --json
check "corrupt record exits 1 with --json" eq "$RC" 1
check "--json still prints the good records" jqt 'type == "array" and length > 10' <<<"$OUT"
printf '%s\n' '[1]' >"$RUNS/o__bad__1.json"
run "$STATUS"
check "a non-object record exits 1" eq "$RC" 1
rm -f "$RUNS/o__bad__1.json"

echo "-- state directory resolution"
mkdir -p "$HOME/.local/state/do-no-work/team/runs"
printf '%s\n' '{"repo":"o/h","issue":1,"status":"handoff","runs":1}' >"$HOME/.local/state/do-no-work/team/runs/o__h__1.json"
OUT="$(env -u TEAM_STATE_DIR "$STATUS")"
check "falls back to the default state path under HOME" has "$OUT" "o/h#1"
mkdir -p "$TMP/xdg-state/do-no-work/team/runs"
printf '%s\n' '{"repo":"o/x","issue":2,"status":"blocked","runs":1,"reason":"r"}' >"$TMP/xdg-state/do-no-work/team/runs/o__x__2.json"
OUT="$(env -u TEAM_STATE_DIR XDG_STATE_HOME="$TMP/xdg-state" "$STATUS")"
check "honours XDG_STATE_HOME" has "$OUT" "o/x#2"
check "XDG_STATE_HOME wins over the HOME default" lacks "$OUT" "o/h#1"
rec o__n__1 '{"repo":"o/n","issue":1,"status":"handoff","runs":1}'
run "$STATUS"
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
run "$STATUS"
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
run "$STATUS" --json
check "questions: --json carries the fields" jqt '.[] | select(.issue == 1) | .questions == 2 and .question == "Keep the old column order?" and .status == "question"' <<<"$OUT"
check "questions: --json stays one array" jqt 'type == "array" and length == 6' <<<"$OUT"
check "questions: --json has no summary line" eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1
check "questions: gh and claude were never invoked" test ! -e "$FAKE_INVOKED"
rm -f "$RUNS"/*.json
rec o__q__7 "$(jq -nc --arg s "$(ago 100)" --arg e "$(ago 50)" '{repo:"o/q",issue:7,status:"failed",runs:1,questions:2,started:$s,ended:$e,pr:"",reason:"question cap reached",worktree:"/w/q7"}')"
run "$STATUS"
check "questions: asked rounds on a closed-out run still count" matches "$OUT" '^questions +0 open, 2 asked$'
export TEAM_STATE_DIR="$SAVED_STATE"
RUNS="$TEAM_STATE_DIR/runs"

echo "-- miner rates edge cases"
SAVED_STATE="$TEAM_STATE_DIR"
export TEAM_STATE_DIR="$TMP/mstate"
MINER="$TEAM_STATE_DIR/miner"
mkdir -p "$TEAM_STATE_DIR"
run "$STATUS"
check "no miner record: miner none yet" matches "$OUT" '^miner +none yet$'
check "no miner record: no trust line" lacks "$OUT" "trust"
mkdir -p "$MINER"
miner_rec 2026-12-17 3 1 2
run "$STATUS"
check "rates round to one decimal" matches "$OUT" '^trust  7d  revert rate 1/3 \(33\.3%\)  fixed within 14d 2/3 \(66\.7%\)$'
miner_rec 2026-12-18 0 0 0
run "$STATUS"
check "no merged PRs: both rates are n/a" matches "$OUT" '^trust  7d  revert rate n/a  fixed within 14d n/a$'
check "no merged PRs: no division was attempted" eq "$RC" 0
jq -c '. + {date:"2026-12-19", status:"failed", rates:null}' "$MINER/2026-12-18.json" >"$MINER/2026-12-19.json"
run "$STATUS"
check "a failed record shows on the miner line" matches "$OUT" '^miner +2026-12-19 +status=failed '
check "a record without rates prints no trust line" lacks "$OUT" "trust"
jq -nc '{date:"2026-12-18",rates:{window_days:7,merged:40,reverted:2,fixed_14d:3,by_repo:[]}}' >"$MINER/last-good.json"
run "$STATUS"
check "a failed run shows the last good rates, their date and the failure" \
  matches "$OUT" '^trust  7d  revert rate 2/40 \(5\.0%\)  fixed within 14d 3/40 \(7\.5%\)  as of 2026-12-18  run 2026-12-19 failed$'
jq -c '. + {date:"2026-12-19",status:"failed"}' "$MINER/2026-12-18.json" >"$MINER/2026-12-19.json"
run "$STATUS"
check "a failed run that still has rates shows them and the failure, without an as-of date" \
  matches "$OUT" '^trust  7d  revert rate n/a  fixed within 14d n/a  run 2026-12-19 failed$'
miner_rec 2026-12-19 5 1 1
run "$STATUS"
check "a good newest run ignores the last good file" \
  matches "$OUT" '^trust  7d  revert rate 1/5 \(20\.0%\)  fixed within 14d 1/5 \(20\.0%\)$'
jq -c '. + {status:"failed",rates:null}' "$MINER/2026-12-19.json" >"$MINER/2026-12-19.new"
mv "$MINER/2026-12-19.new" "$MINER/2026-12-19.json"
printf '{"date": ' >"$MINER/ledger.json"
run "$STATUS"
check "an unreadable ledger exits 1 and is named" bash -c '[ "$1" = 1 ] && [[ "$2" == *ledger.json* ]]' _ "$RC" "$ERR"
echo '{}' >"$MINER/ledger.json"
run "$STATUS"
check "an empty ledger prints no tally" bash -c '[ "$1" = 0 ] && [[ "$2" != *tally* ]]' _ "$RC" "$OUT"
jq -n '[range(0; 25) as $i | {key: ("f\($i)"), value: {url: "u", repo: "o/r", instances: [], rule: "bash: rule \($i) -> x\u0007y", events: ["a", "b"], state: "draft"}}] | from_entries' >"$MINER/ledger.json"
run "$STATUS"
check "the tally lists 20 rows and counts the rest" bash -c '[ "$(printf "%s\n" "$1" | grep -c "^  draft ")" = 20 ] && [[ "$1" == *"  ... 5 more"* ]] && [[ "$1" == *"25 classes"* ]]' _ "$OUT"
check "control characters in a rule are not printed" bash -c '[[ "$1" != *$'"'"'\a'"'"'* ]]' _ "$OUT"
rm "$MINER/ledger.json"
run "$STATUS"
check "no ledger prints no tally" bash -c '[ "$1" = 0 ] && [[ "$2" != *tally* ]]' _ "$RC" "$OUT"
printf '{"date": ' >"$MINER/last-good.json"
run "$STATUS"
check "an unreadable last good file exits 1 and is named" bash -c '[ "$1" = 1 ] && [[ "$2" == *last-good.json* ]]' _ "$RC" "$ERR"
mv "$MINER/last-good.json" "$TMP/last-good.bad"
printf '{"date": ' >"$MINER/2026-12-20.json"
run "$STATUS"
check "an unreadable miner record exits 1" eq "$RC" 1
check "an unreadable miner record is named" has "$ERR" "2026-12-20.json"
export TEAM_STATE_DIR="$SAVED_STATE"
MINER="$TEAM_STATE_DIR/miner"

echo "-- arguments"
run "$STATUS" --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-status"
run "$STATUS" -h
check "-h exits 0" eq "$RC" 0
run "$STATUS" --bogus
check "unknown flag exits 2" eq "$RC" 2
check "unknown flag is named" has "$ERR" "--bogus"
run "$STATUS" extra
check "positional argument exits 2" eq "$RC" 2

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
