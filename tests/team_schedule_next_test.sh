#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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
matches() { printf '%s\n' "$1" | grep -Eq -- "$2"; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export TZ=UTC
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME" "$TEAM_CONFIG_DIR"
BIN="$TMP/bin"
FAKES="$TMP/fakes"
export FAKE_LOG="$TMP/fake.log"
export FAKE_STATE="$TMP/fake-state"
mkdir -p "$BIN" "$FAKES" "$FAKE_STATE"
cp "$REPO/bin/team-schedule" "$REPO/bin/team-lib.sh" "$REPO/bin/team-authority.sh" "$BIN/"
for tool in team-dispatch team-librarian team-miner; do
  printf '#!/bin/bash\nexit 0\n' >"$BIN/$tool"
  chmod +x "$BIN/$tool"
done
SCHEDULE="$BIN/team-schedule"
fake() {
  cat >"$FAKES/$1"
  chmod +x "$FAKES/$1"
}
fake systemctl <<'FAKE'
#!/bin/bash
echo "systemctl $*" >>"$FAKE_LOG"
case "$*" in
  "--user show-environment") exit 0 ;;
  *list-timers*) [ -f "$FAKE_TIMERS" ] && cat "$FAKE_TIMERS" || echo '[]' ;;
  *"show -p ActiveState --value dnw-team-dispatch.service"*)
    [ -z "${FAKE_SHOW_ERR:-}" ] || { echo "$FAKE_SHOW_ERR" >&2; exit 1; }
    echo "${FAKE_ACTIVE:-inactive}"
    ;;
  *) exit 2 ;;
esac
FAKE
fake launchctl <<'FAKE'
#!/bin/bash
echo "launchctl $*" >>"$FAKE_LOG"
case "$1" in
  print) [ -e "$FAKE_STATE/loaded/${2##*/}" ] ;;
  bootstrap) : >"$FAKE_STATE/loaded/$(basename "$3" .plist)" ;;
  bootout) rm -f "$FAKE_STATE/loaded/${2##*/}" ;;
esac
FAKE
fake crontab <<'FAKE'
#!/bin/bash
echo "crontab $*" >>"$FAKE_LOG"
[ "$1" = "-l" ] || exit 2
if [ -f "$FAKE_CRONTAB" ]; then cat "$FAKE_CRONTAB"; exit 0; fi
echo "${FAKE_CRONTAB_ERR:-crontab: no crontab for tester}" >&2
exit 1
FAKE
fake date <<'FAKE'
#!/bin/bash
if [ "$*" = "+%s" ] && [ -n "${FAKE_NOW:-}" ]; then
  echo "$FAKE_NOW"
  exit 0
fi
for real in /bin/date /usr/bin/date; do
  [ -x "$real" ] && exec "$real" "$@"
done
exit 127
FAKE
export PATH="$FAKES:$PATH"
export FAKE_TIMERS="$TMP/timers.json" FAKE_CRONTAB="$TMP/crontab"
OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}
MIN='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine"}'
cfg() { jq -c "$1" <<<"$MIN" >"$TEAM_CONFIG_DIR/config.json"; }
fresh() {
  rm -rf "$HOME" "$FAKE_STATE" "$FAKE_TIMERS" "$FAKE_CRONTAB"
  mkdir -p "$HOME" "$FAKE_STATE/loaded"
  : >"$FAKE_LOG"
  unset FAKE_CRONTAB_ERR
  export TZ=UTC
}
epoch() { jq -nr --arg t "$1" '$t | fromdateiso8601'; }
utc_weekday() { jq -nr --arg t "$1" '$t | fromdateiso8601 | strftime("%w")'; }
local_weekday() { jq -nr --arg t "$1" '$t | fromdateiso8601 | strflocaltime("%w")'; }
within_a_week() { local e now; e="$(epoch "$1")"; now="$(date +%s)"; [ "$e" -gt "$now" ] && [ $((e - now)) -le 604800 ]; }
fresh
cfg '. + {scheduler: "systemd"}'
printf '%s\n' '[{"next":1797997257876181,"unit":"engraph.timer"},{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"},{"next":1798039800000000,"unit":"dnw-team-librarian.timer"},{"next":1798342200000000,"unit":"dnw-team-miner.timer"},{"next":1798086600000000,"unit":"dnw-team-gc.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "systemd next exits 0" eq "$RC" 0
check "systemd gc is the timer's next in UTC" eq "$(jq -r .gc <<<"$OUT")" "2026-12-24T04:30:00Z"
check "systemd dispatch is the timer's next in UTC" eq "$(jq -r .dispatch <<<"$OUT")" "2026-12-23T03:40:57Z"
check "systemd librarian is the timer's next in UTC" eq "$(jq -r .librarian <<<"$OUT")" "2026-12-23T15:30:00Z"
check "systemd miner is the timer's next in UTC" eq "$(jq -r .miner <<<"$OUT")" "2026-12-27T03:30:00Z"
check "systemd with every timer known has nothing unknown" eq "$(jq -c .unknown <<<"$OUT")" '{}'
printf '%s\n' '[{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"},{"next":1798039800000000,"unit":"dnw-team-librarian.timer"},{"next":1798342200000000,"unit":"dnw-team-miner.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "systemd without a gc timer still exits 0" eq "$RC" 0
check "systemd gc is null with its reason" eq "$(jq -c '[.gc, .unknown.gc]' <<<"$OUT")" '[null,"dnw-team-gc.timer has no next run; run team-schedule install"]'
check "systemd without a gc timer keeps the other times" eq "$(jq -r .miner <<<"$OUT")" "2026-12-27T03:30:00Z"
printf '%s\n' '[{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"},{"next":1798039800000000,"unit":"dnw-team-librarian.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "systemd without a miner timer still exits 0" eq "$RC" 0
check "systemd miner is null with a reason" eq "$(jq -c '[.miner, (.unknown.miner | length > 0)]' <<<"$OUT")" '[null,true]'
check "systemd without a miner timer keeps the other times" eq "$(jq -r .librarian <<<"$OUT")" "2026-12-23T15:30:00Z"
NO_DISPATCH_NEXT='[{"unit":"dnw-team-dispatch.timer"},{"next":1798039800000000,"unit":"dnw-team-librarian.timer"},{"next":1798342200000000,"unit":"dnw-team-miner.timer"},{"next":1798086600000000,"unit":"dnw-team-gc.timer"}]'
printf '%s\n' "$NO_DISPATCH_NEXT" >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "dispatch without next and an idle service keeps the no-next reason" \
  eq "$(jq -c '[.dispatch, .unknown.dispatch]' <<<"$OUT")" '[null,"dnw-team-dispatch.timer has no next run"]'
check "dispatch without next still exits 0 and keeps the other times" eq "$RC:$(jq -r .gc <<<"$OUT")" "0:2026-12-24T04:30:00Z"
FAKE_ACTIVE=active run "$SCHEDULE" next
check "dispatch without next and a running service says a tick is running" \
  eq "$(jq -c '[.dispatch, .unknown.dispatch]' <<<"$OUT")" '[null,"a dispatcher tick is running now; the timer is rescheduled when it exits"]'
check "a running dispatcher tick leaves the other reasons alone" eq "$(jq -c '.unknown | keys' <<<"$OUT")" '["dispatch"]'
FAKE_ACTIVE=activating run "$SCHEDULE" next
check "an activating service also counts as running" has "$(jq -r .unknown.dispatch <<<"$OUT")" "tick is running now"
FAKE_SHOW_ERR="Failed to connect to bus" run "$SCHEDULE" next
check "a failing systemctl show is reported as the reason" \
  eq "$(jq -r .unknown.dispatch <<<"$OUT")" "dnw-team-dispatch.timer has no next run; systemctl --user show dnw-team-dispatch.service failed: Failed to connect to bus"
check "a failing systemctl show keeps dispatch null and exits 0" eq "$RC:$(jq -c .dispatch <<<"$OUT")" "0:null"
: >"$FAKE_LOG"
printf '%s\n' '[{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"}]' >"$FAKE_TIMERS"
FAKE_ACTIVE=active run "$SCHEDULE" next
check "a dispatch timer with a next run never asks about the service" eq "$(grep -c 'show' "$FAKE_LOG" || true)" 0
printf '%s\n' '[{"next":1798342200000000,"unit":"dnw-team-miner.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "a miner timer alone is a known time, exit 0" eq "$RC" 0
check "a miner timer alone nulls dispatch and librarian with reasons" \
  eq "$(jq -c '[.dispatch, .librarian, (.unknown.dispatch | length > 0), (.unknown.librarian | length > 0)]' <<<"$OUT")" '[null,null,true,true]'
printf '%s\n' '[{"next":1798086600000000,"unit":"dnw-team-gc.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "a gc timer alone is a known time, exit 0" eq "$RC" 0
check "a gc timer alone gives the gc time" eq "$(jq -r .gc <<<"$OUT")" "2026-12-24T04:30:00Z"
check "a gc timer alone nulls the others with reasons" \
  eq "$(jq -c '[.dispatch, .librarian, .miner, (.unknown | keys)]' <<<"$OUT")" '[null,null,null,["dispatch","librarian","miner"]]'
printf '%s\n' '[{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "one systemd timer missing still exits 0" eq "$RC" 0
check "missing timer is null with a reason" eq "$(jq -c '[.librarian, (.unknown.librarian | length > 0)]' <<<"$OUT")" '[null,true]'
check "missing miner timer is null with a reason" eq "$(jq -c '[.miner, (.unknown.miner | length > 0)]' <<<"$OUT")" '[null,true]'
printf '%s\n' '[{"next":1797997257876181,"unit":"engraph.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "no systemd timer exits 1" eq "$RC" 1
check "no systemd timer says so" has "$ERR" "no team timer is installed"
echo 'not json' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "unreadable list-timers exits 1" eq "$RC" 1
fresh
cfg '. + {scheduler: "launchd", librarian_at: "02:30"}'
run "$SCHEDULE" next
check "launchd with nothing loaded exits 1" eq "$RC" 1
check "launchd with nothing loaded says so" has "$ERR" "no team timer is installed"
"$SCHEDULE" install >/dev/null 2>&1
run "$SCHEDULE" next
check "launchd exits 0" eq "$RC" 0
check "launchd librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "launchd dispatch is null with a reason" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
check "launchd miner is the next 03:30" has "$(jq -r .miner <<<"$OUT")" "T03:30:00Z"
check "launchd miner falls on a Sunday" eq "$(utc_weekday "$(jq -r .miner <<<"$OUT")")" 0
check "launchd miner is at most a week away" within_a_week "$(jq -r .miner <<<"$OUT")"
check "launchd gc is the next 04:30" has "$(jq -r .gc <<<"$OUT")" "T04:30:00Z"
check "launchd with the gc loaded has no unknown gc" eq "$(jq -c '.unknown | has("gc")' <<<"$OUT")" false
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-gc"
run "$SCHEDULE" next
check "launchd without the gc agent still exits 0" eq "$RC" 0
check "launchd gc is null with its reason" eq "$(jq -c '[.gc, .unknown.gc]' <<<"$OUT")" '[null,"dev.do-no-work.team-gc is not loaded; run team-schedule install"]'
: >"$FAKE_STATE/loaded/dev.do-no-work.team-gc"
cfg '. + {scheduler: "launchd", librarian_at: "03:00", miner_at: "05:00"}'
run "$SCHEDULE" next
check "launchd reads the installed plist, not the config" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "launchd reads the installed miner plist, not the config" has "$(jq -r .miner <<<"$OUT")" "T03:30:00Z"
TZ='<+1030>-10:30' run "$SCHEDULE" next
check "launchd local time follows the zone (02:30 at +10:30 is 16:00Z)" has "$(jq -r .librarian <<<"$OUT")" "T16:00:00Z"
check "launchd miner local time follows the zone (03:30 at +10:30 is 17:00Z)" has "$(jq -r .miner <<<"$OUT")" "T17:00:00Z"
check "launchd miner weekday is the local Sunday, not the UTC one" \
  eq "$(TZ='<+1030>-10:30' local_weekday "$(jq -r .miner <<<"$OUT")")" 0
check "launchd with the miner loaded has no unknown miner" eq "$(jq -c '.unknown | has("miner")' <<<"$OUT")" false
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-miner"
run "$SCHEDULE" next
check "launchd with the miner not loaded nulls it with a reason" eq "$(jq -c '[.miner, (.unknown.miner | length > 0)]' <<<"$OUT")" '[null,true]'
: >"$FAKE_STATE/loaded/dev.do-no-work.team-miner"
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
run "$SCHEDULE" next
check "launchd with only the librarian loaded says the dispatch agent is not loaded" has "$(jq -r .unknown.dispatch <<<"$OUT")" "dispatch agent is not loaded"
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-librarian"
run "$SCHEDULE" next
check "launchd with only the miner loaded exits 0" eq "$RC" 0
check "launchd with only the miner loaded gives its time" has "$(jq -r .miner <<<"$OUT")" "T03:30:00Z"
check "launchd with only the miner loaded nulls the librarian with a reason" eq "$(jq -c '[.librarian, (.unknown.librarian | length > 0)]' <<<"$OUT")" '[null,true]'
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-miner"
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-gc"
: >"$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
run "$SCHEDULE" next
check "launchd with only dispatch loaded exits 1" eq "$RC" 1
check "launchd with only dispatch loaded says why" has "$ERR" "does not expose"
check "launchd with only dispatch loaded says what to run" has "$ERR" "run team-schedule install"
: >"$FAKE_STATE/loaded/dev.do-no-work.team-gc"
run "$SCHEDULE" next
check "launchd with dispatch and gc loaded exits 0" eq "$RC" 0
check "launchd with dispatch and gc loaded gives the gc time" has "$(jq -r .gc <<<"$OUT")" "T04:30:00Z"
check "launchd with dispatch and gc loaded nulls dispatch with a reason" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
run "$SCHEDULE" next
check "launchd with only gc loaded exits 0" eq "$RC" 0
check "launchd with only gc loaded gives the gc time" has "$(jq -r .gc <<<"$OUT")" "T04:30:00Z"
check "launchd with only gc loaded says the dispatch agent is not loaded" has "$(jq -r .unknown.dispatch <<<"$OUT")" "dispatch agent is not loaded"
fresh
cfg '. + {scheduler: "cron", dispatch_every_minutes: 10, librarian_at: "02:30"}'
run "$SCHEDULE" next
check "cron with no crontab exits 1" eq "$RC" 1
check "cron with no crontab says so" has "$ERR" "no team timer is installed"
"$SCHEDULE" print >"$FAKE_CRONTAB"
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
check "cron dispatch is on a 10 minute mark" test "$(epoch "$d")" -gt 0 -a $(($(epoch "$d") % 600)) -eq 0
check "cron librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "cron miner is the next Sunday 03:30" has "$(jq -r .miner <<<"$OUT")" "T03:30:00Z"
check "cron miner falls on a Sunday" eq "$(utc_weekday "$(jq -r .miner <<<"$OUT")")" 0
check "cron miner is at most a week away" within_a_week "$(jq -r .miner <<<"$OUT")"
check "cron gc is the next 04:30" has "$(jq -r .gc <<<"$OUT")" "T04:30:00Z"
check "cron with every line has nothing unknown" eq "$(jq -c .unknown <<<"$OUT")" '{}'
grep -vF -- ' --gc' "$FAKE_CRONTAB" | grep -v 'worktree gc' >"$TMP/crontab.nogc"
cp "$FAKE_CRONTAB" "$TMP/crontab.full"
cp "$TMP/crontab.nogc" "$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron without a gc line still exits 0" eq "$RC" 0
check "cron gc is null with its reason" eq "$(jq -c '[.gc, .unknown.gc]' <<<"$OUT")" '[null,"no team-dispatch --gc line in the crontab; run team-schedule install"]'
cp "$TMP/crontab.full" "$FAKE_CRONTAB"
cfg '. + {scheduler: "cron", dispatch_every_minutes: 20, librarian_at: "03:00"}'
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
check "cron reads the installed lines, not the config (librarian)" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "cron reads the installed lines, not the config (dispatch)" test $(($(epoch "$d") % 600)) -eq 0
cfg '. + {scheduler: "cron", dispatch_every_minutes: 60, librarian_at: "02:30"}'
"$SCHEDULE" print >"$FAKE_CRONTAB"
TZ='<+1030>-10:30' run "$SCHEDULE" next
check "cron local time follows the zone (02:30 at +10:30 is 16:00Z)" has "$(jq -r .librarian <<<"$OUT")" "T16:00:00Z"
check "cron hourly local mark is :30 UTC at +10:30" matches "$(jq -r .dispatch <<<"$OUT")" 'T[0-9]{2}:30:00Z'
check "cron miner local time follows the zone (03:30 at +10:30 is 17:00Z)" has "$(jq -r .miner <<<"$OUT")" "T17:00:00Z"
check "cron miner weekday is the local Sunday, not the UTC one" \
  eq "$(TZ='<+1030>-10:30' local_weekday "$(jq -r .miner <<<"$OUT")")" 0
printf '%s\n' "#30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" "# */10 * * * * $BIN/team-dispatch" "#30 3 * * 0 $BIN/team-miner" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "commented crontab lines are not timers" eq "$RC" 1
printf '%s\n' "#*/10 * * * * $BIN/team-dispatch" "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron with only the librarian line nulls dispatch" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
check "cron without a miner line nulls it with a reason" eq "$(jq -c '[.miner, (.unknown.miner | length > 0)]' <<<"$OUT")" '[null,true]'
GC_LINE="30 4 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch --gc'"
printf '%s\n' "$GC_LINE" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron with only the gc line is a known time, exit 0" eq "$RC" 0
check "cron with only the gc line gives the gc time" has "$(jq -r .gc <<<"$OUT")" "T04:30:00Z"
check "cron with only the gc line nulls dispatch with a reason" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
printf '%s\n' "$GC_LINE" "*/10 * * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
check "a gc line above the dispatch line is not read as the dispatcher" test "$(epoch "$d")" -gt 0 -a $(($(epoch "$d") % 600)) -eq 0
printf '%s\n' "#*/10 * * * * $BIN/team-dispatch" "$GC_LINE" "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "a paused dispatcher with a gc line still nulls dispatch" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
printf '%s\n' "30 3 * * 7 $BIN/team-miner" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "a miner line alone is a known time, exit 0" eq "$RC" 0
check "cron day-of-week 7 is Sunday" eq "$(utc_weekday "$(jq -r .miner <<<"$OUT")")" 0
printf '%s\n' "30 3 * * 1 $BIN/team-miner" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron miner on Monday falls on a Monday" eq "$(utc_weekday "$(jq -r .miner <<<"$OUT")")" 1
printf '%s\n' "30 3 * * 1-5 $BIN/team-miner" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "a weekday range is unsupported and exits 1" eq "$RC" 1
printf '%s\n' "30 3 * * 8 $BIN/team-miner" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "day-of-week 8 is unsupported and exits 1" eq "$RC" 1
printf '%s\n' "5 4 1 * * $BIN/team-dispatch" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "unsupported cron fields exit 1" eq "$RC" 1
DST_ZONE='AEST-10AEDT,M10.1.0,M4.1.0/3'
printf '%s\n' "30 23 * * 0 $BIN/team-miner" >"$FAKE_CRONTAB"
FAKE_NOW="$(epoch 2026-09-30T02:00:00Z)" TZ="$DST_ZONE" run "$SCHEDULE" next
check "weekly next skips no Sunday when spring-forward falls on it (Sun 23:30 AEDT)" eq "$(jq -r .miner <<<"$OUT")" "2026-10-04T12:30:00Z"
printf '%s\n' "30 0 * * 1 $BIN/team-miner" >"$FAKE_CRONTAB"
FAKE_NOW="$(epoch 2026-04-04T01:00:00Z)" TZ="$DST_ZONE" run "$SCHEDULE" next
check "weekly next is not a day late across fall-back (Mon 00:30 AEST)" eq "$(jq -r .miner <<<"$OUT")" "2026-04-05T14:30:00Z"
printf '%s\n' "30 2 * * 0 $BIN/team-miner" >"$FAKE_CRONTAB"
FAKE_NOW="$(epoch 2026-09-30T02:00:00Z)" TZ="$DST_ZONE" run "$SCHEDULE" next
check "a time inside the skipped spring-forward hour is the time cron fires (03:30 AEDT)" eq "$(jq -r .miner <<<"$OUT")" "2026-10-03T16:30:00Z"
printf '%s\n' "30 3 * * 0 $BIN/team-miner" >"$FAKE_CRONTAB"
FAKE_NOW="$(epoch 2026-12-27T03:00:00Z)" TZ=UTC run "$SCHEDULE" next
check "weekly next on the day, before the time, is today" eq "$(jq -r .miner <<<"$OUT")" "2026-12-27T03:30:00Z"
FAKE_NOW="$(epoch 2026-12-27T03:30:01Z)" TZ=UTC run "$SCHEDULE" next
check "weekly next just after the time is a week on" eq "$(jq -r .miner <<<"$OUT")" "2027-01-03T03:30:00Z"
FAKE_NOW="$(epoch 2026-12-27T03:29:59Z)" TZ=UTC run "$SCHEDULE" next
check "weekly next one second before the time is that second" eq "$(jq -r .miner <<<"$OUT")" "2026-12-27T03:30:00Z"
rm -f "$FAKE_CRONTAB"
FAKE_CRONTAB_ERR="crontab: cannot read the spool: permission denied" run "$SCHEDULE" next
check "a real crontab -l failure exits 1" eq "$RC" 1
check "a real crontab -l failure carries its reason" has "$ERR" "permission denied"
cfg '. + {scheduler: "systemd"}'
run "$SCHEDULE" next extra
check "extra argument exits 2" eq "$RC" 2
rm -f "$TEAM_CONFIG_DIR/config.json"
run "$SCHEDULE" next
check "missing config exits 2" eq "$RC" 2

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
