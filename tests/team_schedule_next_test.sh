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
[ "$1" = print ] && [ -e "$FAKE_STATE/loaded/${2##*/}" ]
FAKE
fake crontab <<'FAKE'
#!/bin/bash
echo "crontab $*" >>"$FAKE_LOG"
[ "$1" = "-l" ] && [ -f "$FAKE_CRONTAB" ] && cat "$FAKE_CRONTAB"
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
  unset FAKE_UNAME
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
: >"$FAKE_STATE/loaded/dev.do-no-work.team-dispatch"
: >"$FAKE_STATE/loaded/dev.do-no-work.team-librarian"
run "$SCHEDULE" next
ahead="$(secs_ahead "$(jq -r .librarian <<<"$OUT")")"
check "launchd exits 0" eq "$RC" 0
check "launchd librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
check "launchd librarian is within a day" test "$ahead" -gt 0 -a "$ahead" -le 86400
check "launchd dispatch is null with a reason" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'

echo "-- cron"
fresh
cfg '. + {scheduler: "cron", dispatch_every_minutes: 10, librarian_at: "02:30"}'
run "$SCHEDULE" next
check "cron with no crontab exits 1" eq "$RC" 1
check "cron with no crontab says so" has "$ERR" "no team timer is installed"
printf '%s\n' "*/10 * * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch'" "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
d="$(jq -r .dispatch <<<"$OUT")"
ahead="$(secs_ahead "$d")"
check "cron exits 0" eq "$RC" 0
check "cron dispatch is on a 10 minute mark" test "$(epoch "$d")" -gt 0 -a $(($(epoch "$d") % 600)) -eq 0
check "cron dispatch is within 10 minutes" test "$ahead" -gt 0 -a "$ahead" -le 600
check "cron librarian is the next 02:30" has "$(jq -r .librarian <<<"$OUT")" "T02:30:00Z"
printf '%s\n' "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'" >"$FAKE_CRONTAB"
run "$SCHEDULE" next
check "cron with only the librarian line nulls dispatch" eq "$(jq -c '[.dispatch, (.unknown.dispatch | length > 0)]' <<<"$OUT")" '[null,true]'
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
