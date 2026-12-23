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
cp "$REPO/bin/team-schedule" "$REPO/bin/team-lib.sh" "$BIN/"
for tool in team-dispatch team-librarian; do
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
fake uname <<'FAKE'
#!/bin/bash
echo "${FAKE_UNAME:-Linux}"
FAKE
fake gh <<'FAKE'
#!/bin/bash
echo "gh $*" >>"$FAKE_LOG"
exit 99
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
  unset FAKE_UNAME FAKE_CRONTAB_ERR
  export TZ=UTC
}
epoch() { jq -nr --arg t "$1" '$t | fromdateiso8601'; }
secs_ahead() { echo $(($(epoch "$1") - $(date +%s))); }

echo "-- systemd"
fresh
cfg '. + {scheduler: "systemd"}'
printf '%s\n' '[{"next":1797997257876181,"unit":"engraph.timer"},{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"},{"next":1798039800000000,"unit":"dnw-team-librarian.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "systemd next exits 0" eq "$RC" 0
check "systemd dispatch is the timer's next in UTC" eq "$(jq -r .dispatch <<<"$OUT")" "2026-12-23T03:40:57Z"
check "systemd librarian is the timer's next in UTC" eq "$(jq -r .librarian <<<"$OUT")" "2026-12-23T15:30:00Z"
check "systemd reports the scheduler" eq "$(jq -r .scheduler <<<"$OUT")" systemd
check "systemd miner is null with a reason" eq "$(jq -c '[.miner, (.unknown.miner | length > 0)]' <<<"$OUT")" '[null,true]'
check "systemd output is one object" eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1
check "systemd next only lists timers" eq "$(grep '^systemctl' "$FAKE_LOG" | grep -vc 'list-timers' || true)" 0
check "gh was never called" eq "$(grep -c '^gh' "$FAKE_LOG" || true)" 0

printf '%s\n' '[{"next":1797997257876181,"unit":"dnw-team-dispatch.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "one systemd timer missing still exits 0" eq "$RC" 0
check "missing timer is null with a reason" eq "$(jq -c '[.librarian, (.unknown.librarian | length > 0)]' <<<"$OUT")" '[null,true]'

printf '%s\n' '[{"next":1797997257876181,"unit":"engraph.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "no systemd timer exits 1" eq "$RC" 1
check "no systemd timer prints nothing on stdout" eq "$OUT" ""
check "no systemd timer says so" has "$ERR" "no team timer is installed"

printf '%s\n' '[{"next":0,"unit":"dnw-team-dispatch.timer"},{"next":null,"unit":"dnw-team-librarian.timer"}]' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "unscheduled timers exit 1" eq "$RC" 1

echo 'not json' >"$FAKE_TIMERS"
run "$SCHEDULE" next
check "unreadable list-timers exits 1" eq "$RC" 1
check "unreadable list-timers says why" has "$ERR" "list-timers"

echo "-- launchd"
fresh
cfg '. + {scheduler: "launchd", librarian_at: "02:30"}'
run "$SCHEDULE" next
check "launchd with nothing loaded exits 1" eq "$RC" 1
check "launchd with nothing loaded prints nothing on stdout" eq "$OUT" ""
check "launchd with nothing loaded says so" has "$ERR" "no team timer is installed"
"$SCHEDULE" install >/dev/null 2>&1
run "$SCHEDULE" next
ahead="$(secs_ahead "$(jq -r .librarian <<<"$OUT")")"
check "launchd exits 0" eq "$RC" 0
check "launchd librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "launchd librarian is within a day" test "$ahead" -gt 0 -a "$ahead" -le 86400
check "launchd dispatch is null with a reason" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
cfg '. + {scheduler: "launchd", librarian_at: "03:00"}'
run "$SCHEDULE" next
check "launchd reads the installed plist, not the config" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
TZ=Australia/Adelaide run "$SCHEDULE" next
check "launchd local time follows the zone (02:30 at +10:30 is 16:00Z)" has "$(jq -r .librarian <<<"$OUT")" "T16:00:00Z"
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
run "$SCHEDULE" next
check "launchd with only the librarian loaded exits 0" eq "$RC" 0
rm -f "$FAKE_STATE/loaded/dev.do-no-work.team-librarian"
: >"$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
run "$SCHEDULE" next
check "launchd with only dispatch loaded exits 1" eq "$RC" 1
check "launchd with only dispatch loaded prints nothing on stdout" eq "$OUT" ""
check "launchd with only dispatch loaded does not say nothing is installed" eq "$(grep -c 'no team timer is installed' <<<"$ERR" || true)" 0
check "launchd with only dispatch loaded says why" has "$ERR" "does not expose"

echo "-- cron"
fresh
cfg '. + {scheduler: "cron", dispatch_every_minutes: 10, librarian_at: "02:30"}'
run "$SCHEDULE" next
check "cron with no crontab exits 1" eq "$RC" 1
check "cron with no crontab says so" has "$ERR" "no team timer is installed"
"$SCHEDULE" print >"$FAKE_CRONTAB"
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
ahead="$(secs_ahead "$d")"
check "cron exits 0" eq "$RC" 0
check "cron dispatch is on a 10 minute mark" test "$(epoch "$d")" -gt 0 -a $(($(epoch "$d") % 600)) -eq 0
check "cron dispatch is within 10 minutes" test "$ahead" -gt 0 -a "$ahead" -le 600
check "cron librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
cfg '. + {scheduler: "cron", dispatch_every_minutes: 20, librarian_at: "03:00"}'
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
check "cron reads the installed lines, not the config (librarian)" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "cron reads the installed lines, not the config (dispatch)" test $(($(epoch "$d") % 600)) -eq 0 -a "$(secs_ahead "$d")" -le 600
cfg '. + {scheduler: "cron", dispatch_every_minutes: 60, librarian_at: "02:30"}'
"$SCHEDULE" print >"$FAKE_CRONTAB"
TZ=Australia/Adelaide run "$SCHEDULE" next
check "cron local time follows the zone (02:30 at +10:30 is 16:00Z)" has "$(jq -r .librarian <<<"$OUT")" "T16:00:00Z"
check "cron hourly local mark is :30 UTC at +10:30" matches "$(jq -r .dispatch <<<"$OUT")" 'T[0-9]{2}:30:00Z'
printf '%s\n' "#30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" "# */10 * * * * $BIN/team-dispatch" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "commented crontab lines are not timers" eq "$RC" 1
check "commented crontab lines say no timer" has "$ERR" "no team timer is installed"
printf '%s\n' "#*/10 * * * * $BIN/team-dispatch" "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron with only the librarian line nulls dispatch" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
printf '%s\n' "5 4 * * 1 $BIN/team-dispatch" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "unsupported cron fields exit 1" eq "$RC" 1
check "unsupported cron fields are named" has "$ERR" "5 4 * * 1"
rm -f "$FAKE_CRONTAB"
FAKE_CRONTAB_ERR="crontab: cannot read the spool: permission denied" run "$SCHEDULE" next
check "a real crontab -l failure exits 1" eq "$RC" 1
check "a real crontab -l failure carries its reason" has "$ERR" "permission denied"
check "a real crontab -l failure prints nothing on stdout" eq "$OUT" ""
check "cron never edits the crontab" eq "$(grep '^crontab' "$FAKE_LOG" | grep -vc -e ' -l$' || true)" 0

echo "-- usage"
cfg '. + {scheduler: "systemd"}'
run "$SCHEDULE" next extra
check "extra argument exits 2" eq "$RC" 2
rm -f "$TEAM_CONFIG_DIR/config.json"
run "$SCHEDULE" next
check "missing config exits 2" eq "$RC" 2
check "missing config prints nothing on stdout" eq "$OUT" ""

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
