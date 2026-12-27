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
lacks() { ! has "$1" "$2"; }
matches() { printf '%s\n' "$1" | grep -Eq -- "$2"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME" "$TEAM_CONFIG_DIR"

BIN="$TMP/bin"
FAKES="$TMP/fakes"
export FAKE_LOG="$TMP/fake.log"
export FAKE_STATE="$TMP/fake-state"
export FAKE_INVOKED="$TMP/invoked"
mkdir -p "$BIN" "$FAKES" "$FAKE_STATE"

cp "$REPO/bin/team-schedule" "$REPO/bin/team-lib.sh" "$REPO/bin/team-authority.sh" "$BIN/"
for tool in team-dispatch team-librarian team-miner; do
  printf '#!/bin/bash\nexit 0\n' >"$BIN/$tool"
  chmod +x "$BIN/$tool"
done
chmod +x "$BIN/team-schedule"
SCHEDULE="$BIN/team-schedule"

fake() {
  cat >"$FAKES/$1"
  chmod +x "$FAKES/$1"
}

fake systemctl <<'FAKE'
#!/bin/bash
echo "systemctl $*" >>"$FAKE_LOG"
case "$*" in
  "--user show-environment") exit "${FAKE_SYSTEMCTL_PROBE_RC:-0}" ;;
  *list-timers*)
    echo "FAKE-TIMER-TABLE"
    exit 0
    ;;
esac
exit "${FAKE_SYSTEMCTL_RC:-0}"
FAKE

fake launchctl <<'FAKE'
#!/bin/bash
echo "launchctl $*" >>"$FAKE_LOG"
case "$1" in
  print)
    [ -e "$FAKE_STATE/loaded/${2##*/}" ] || exit 113
    echo "state = waiting"
    ;;
  bootstrap)
    if [ "${FAKE_BOOTSTRAP_RC:-0}" -ne 0 ]; then
      echo "Bootstrap failed: 5: Input/output error" >&2
      exit "$FAKE_BOOTSTRAP_RC"
    fi
    mkdir -p "$FAKE_STATE/loaded"
    : >"$FAKE_STATE/loaded/$(basename "$3" .plist)"
    ;;
  bootout)
    [ -e "$FAKE_STATE/loaded/${2##*/}" ] || exit 113
    rm -f "$FAKE_STATE/loaded/${2##*/}"
    ;;
esac
FAKE

fake loginctl <<'FAKE'
#!/bin/bash
echo "loginctl $*" >>"$FAKE_LOG"
case "$1" in
  show-user) echo "Linger=${FAKE_LINGER:-no}" ;;
  *) exit 2 ;;
esac
FAKE

fake uname <<'FAKE'
#!/bin/bash
[ "${1:-}" = "-s" ] || exit 2
echo "${FAKE_UNAME:-Linux}"
FAKE

for tool in gh claude crontab; do
  fake "$tool" <<'FAKE'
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

MIN='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine"}'
cfg() { jq -c "$1" <<<"$MIN" >"$TEAM_CONFIG_DIR/config.json"; }
fresh() {
  rm -rf "$HOME" "$TEAM_STATE_DIR" "$FAKE_STATE"
  mkdir -p "$HOME" "$FAKE_STATE"
  : >"$FAKE_LOG"
  unset FAKE_UNAME FAKE_SYSTEMCTL_PROBE_RC FAKE_SYSTEMCTL_RC FAKE_LINGER FAKE_BOOTSTRAP_RC
}
calls() { grep "^$1 " "$FAKE_LOG" | grep -v 'show-environment' || true; }
files_under() { find "$1" -type f 2>/dev/null | sort; }

UNIT_DIR="$HOME/.config/systemd/user"
AGENT_DIR="$HOME/Library/LaunchAgents"
UIDN="$(id -u)"

expected_systemd() {
  cat <<EOF
==> $UNIT_DIR/dnw-team-dispatch.service <==
[Unit]
Description=do-no-work team dispatcher tick

[Service]
Type=oneshot
Environment=TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR
ExecStart=/usr/bin/env bash -lc '$BIN/team-dispatch'
KillMode=process

==> $UNIT_DIR/dnw-team-dispatch.timer <==
[Unit]
Description=do-no-work team dispatcher timer

[Timer]
OnActiveSec=1min
OnUnitActiveSec=${1}min

[Install]
WantedBy=timers.target

==> $UNIT_DIR/dnw-team-librarian.service <==
[Unit]
Description=do-no-work team librarian run

[Service]
Type=oneshot
Environment=TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR
ExecStart=/usr/bin/env bash -lc '$BIN/team-librarian'

==> $UNIT_DIR/dnw-team-librarian.timer <==
[Unit]
Description=do-no-work team librarian timer

[Timer]
OnCalendar=*-*-* ${2}:00
Persistent=true

[Install]
WantedBy=timers.target

==> $UNIT_DIR/dnw-team-miner.service <==
[Unit]
Description=do-no-work team miner run

[Service]
Type=oneshot
Environment=TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR
ExecStart=/usr/bin/env bash -lc '$BIN/team-miner'

==> $UNIT_DIR/dnw-team-miner.timer <==
[Unit]
Description=do-no-work team miner timer

[Timer]
OnCalendar=Sun *-*-* ${3:-03:30}:00
Persistent=true

[Install]
WantedBy=timers.target

==> $UNIT_DIR/dnw-team-gc.service <==
[Unit]
Description=do-no-work team worktree gc

[Service]
Type=oneshot
Environment=TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR
ExecStart=/usr/bin/env bash -lc '$BIN/team-dispatch --gc'

==> $UNIT_DIR/dnw-team-gc.timer <==
[Unit]
Description=do-no-work team worktree gc timer

[Timer]
OnCalendar=*-*-* 04:30:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
}

out_block() { printf '%s\n' "$OUT" | awk -v h="$1" '/^==> /{p = (index($0, h) > 0); next} p'; }
unit_block() { expected_systemd 10 02:30 | awk -v h="$1" '/^==> /{p = (index($0, h) > 0); next} p'; }

plist_head() {
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.do-no-work.team-$1</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/env</string>
    <string>bash</string>
    <string>-lc</string>
    <string>$BIN/${2:-team-$1}</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>TEAM_CONFIG_DIR</key>
    <string>$TEAM_CONFIG_DIR</string>
  </dict>
EOF
}

plist_tail() {
  cat <<EOF
  <key>StandardOutPath</key>
  <string>$TEAM_STATE_DIR/launchd-$1.log</string>
  <key>StandardErrorPath</key>
  <string>$TEAM_STATE_DIR/launchd-$1.log</string>
</dict>
</plist>
EOF
}

dispatch_plist() {
  plist_head dispatch
  printf '  <key>StartInterval</key>\n  <integer>%s</integer>\n' "$(($1 * 60))"
  printf '  <key>AbandonProcessGroup</key>\n  <true/>\n'
  plist_tail dispatch
}

librarian_plist() {
  plist_head librarian
  printf '  <key>StartCalendarInterval</key>\n  <dict>\n    <key>Hour</key>\n    <integer>%s</integer>\n    <key>Minute</key>\n    <integer>%s</integer>\n  </dict>\n' "$1" "$2"
  plist_tail librarian
}

miner_plist() {
  plist_head miner
  printf '  <key>StartCalendarInterval</key>\n  <dict>\n    <key>Weekday</key>\n    <integer>0</integer>\n    <key>Hour</key>\n    <integer>%s</integer>\n    <key>Minute</key>\n    <integer>%s</integer>\n  </dict>\n' "$1" "$2"
  plist_tail miner
}

gc_plist() {
  plist_head gc "team-dispatch --gc"
  printf '  <key>StartCalendarInterval</key>\n  <dict>\n    <key>Hour</key>\n    <integer>4</integer>\n    <key>Minute</key>\n    <integer>30</integer>\n  </dict>\n'
  plist_tail gc
}

expected_launchd() {
  printf '==> %s <==\n' "$AGENT_DIR/dev.do-no-work.team-dispatch.plist"
  dispatch_plist "$1"
  printf '\n==> %s <==\n' "$AGENT_DIR/dev.do-no-work.team-librarian.plist"
  librarian_plist "$2" "$3"
  printf '\n==> %s <==\n' "$AGENT_DIR/dev.do-no-work.team-miner.plist"
  miner_plist "${4:-3}" "${5:-30}"
  printf '\n==> %s <==\n' "$AGENT_DIR/dev.do-no-work.team-gc.plist"
  gc_plist
}

expected_cron() {
  cat <<EOF
# do-no-work team dispatcher (every ${3})
${1} TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch'
# do-no-work team librarian (daily at ${4})
${2} TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-librarian'
# do-no-work team miner (Sundays at ${6:-03:30})
${5:-30 3 * * 0} TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-miner'
# do-no-work team worktree gc (daily at 04:30)
30 4 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch --gc'
EOF
}

lint_plist() {
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint "$1" >/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import plistlib, sys; plistlib.load(open(sys.argv[1], "rb"))' "$1"
  else
    return 0
  fi
}

echo "-- test doubles are the ones on PATH"
for tool in systemctl launchctl loginctl uname crontab gh claude; do
  check "$tool resolves to the fake" eq "$(command -v "$tool")" "$FAKES/$tool"
done

echo "-- arguments"
cfg '.'
run "$SCHEDULE" --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-schedule"
run "$SCHEDULE"
check "no subcommand exits 2" eq "$RC" 2
check "no subcommand prints usage" has "$ERR" "Usage: team-schedule"
run "$SCHEDULE" bogus
check "unknown subcommand exits 2" eq "$RC" 2
check "unknown subcommand is named" has "$ERR" "bogus"
run "$SCHEDULE" print extra
check "extra argument exits 2" eq "$RC" 2

echo "-- config errors"
rm -f "$TEAM_CONFIG_DIR/config.json"
run "$SCHEDULE" print
check "missing config exits 2" eq "$RC" 2
check "missing config points at examples/team/" has "$ERR" "examples/team/"
cfg '. + {bogus: 1}'
run "$SCHEDULE" print
check "unknown config key exits 2" eq "$RC" 2
check "unknown config key is named" has "$ERR" 'unknown key "bogus"'

echo "-- print systemd"
fresh
cfg '. + {scheduler: "systemd"}'
run "$SCHEDULE" print
check "print systemd exits 0" eq "$RC" 0
check "print systemd matches the expected units" eq "$OUT" "$(expected_systemd 10 02:30)"
check "print systemd writes no files" eq "$(files_under "$HOME")" ""
check "print systemd calls nothing" eq "$(cat "$FAKE_LOG")" ""
check "dispatch timer fires every 10 minutes" has "$OUT" "OnUnitActiveSec=10min"
check "librarian timer fires nightly at 02:30" has "$OUT" "OnCalendar=*-*-* 02:30:00"
check "librarian timer is persistent" has "$(out_block dnw-team-librarian.timer)" "Persistent=true"
check "miner timer fires on Sundays at 03:30" has "$(out_block dnw-team-miner.timer)" "OnCalendar=Sun *-*-* 03:30:00"
check "miner timer is persistent" has "$(out_block dnw-team-miner.timer)" "Persistent=true"
check "the miner timer is not daily" lacks "$(out_block dnw-team-miner.timer)" "OnCalendar=*-*-*"
check "the miner service runs team-miner" has "$(out_block dnw-team-miner.service)" "ExecStart=/usr/bin/env bash -lc '$BIN/team-miner'"
check "the miner service keeps the default kill mode" lacks "$(out_block dnw-team-miner.service)" "KillMode"
check "only the dispatch service keeps detached runs alive after the tick" eq "$(printf '%s\n' "$OUT" | grep -c '^KillMode=process$')" 1
check "KillMode=process sits in the dispatch service" \
  has "$(out_block dnw-team-dispatch.service)" "KillMode=process"
check "the librarian service keeps the default kill mode" lacks "$(out_block dnw-team-librarian.service)" "KillMode"
check "units pin TEAM_CONFIG_DIR" eq "$(printf '%s\n' "$OUT" | grep -c "^Environment=TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR$")" 4
cfg '. + {scheduler: "systemd", dispatch_every_minutes: 7, librarian_at: "04:05", miner_at: "05:15"}'
run "$SCHEDULE" print
check "intervals come from config" eq "$OUT" "$(expected_systemd 7 04:05 05:15)"
cfg '. + {scheduler: "systemd"}'
XDG_CONFIG_HOME="$TMP/xdg" run "$SCHEDULE" print
check "units go under XDG_CONFIG_HOME when set" has "$OUT" "==> $TMP/xdg/systemd/user/dnw-team-dispatch.service <=="
check "scheduler systemd ignores uname" eq "$(FAKE_UNAME=Darwin "$SCHEDULE" print 2>/dev/null)" "$(expected_systemd 10 02:30)"

echo "-- print launchd"
fresh
cfg '. + {scheduler: "launchd"}'
run "$SCHEDULE" print
check "print launchd exits 0" eq "$RC" 0
check "print launchd matches the expected plists" eq "$OUT" "$(expected_launchd 10 2 30)"
check "print launchd writes no files" eq "$(files_under "$HOME")" ""
check "print launchd creates no state dir" test ! -e "$TEAM_STATE_DIR"
check "print launchd gives the miner a Sunday plist" \
  has "$(out_block team-miner.plist)" "<key>Weekday</key>
    <integer>0</integer>"
check "only the dispatch plist abandons its process group" eq "$(printf '%s\n' "$OUT" | grep -c '<key>AbandonProcessGroup</key>')" 1
check "AbandonProcessGroup is true in the dispatch plist" \
  has "$(out_block team-dispatch.plist)" "<key>AbandonProcessGroup</key>
  <true/>"
check "print launchd calls nothing" eq "$(cat "$FAKE_LOG")" ""
cfg '. + {scheduler: "launchd", dispatch_every_minutes: 7, librarian_at: "14:05", miner_at: "16:20"}'
run "$SCHEDULE" print
check "launchd intervals come from config" eq "$OUT" "$(expected_launchd 7 14 5 16 20)"

echo "-- print cron"
fresh
cfg '. + {scheduler: "cron"}'
run "$SCHEDULE" print
check "print cron exits 0" eq "$RC" 0
check "print cron matches the expected lines" eq "$OUT" "$(expected_cron '*/10 * * * *' '30 2 * * *' '10 minutes' '02:30')"
check "print cron never touches the crontab" test ! -e "$FAKE_INVOKED"
cfg '. + {scheduler: "cron", dispatch_every_minutes: 15, librarian_at: "04:05", miner_at: "05:09"}'
run "$SCHEDULE" print
check "cron minutes divide the hour" has "$OUT" "*/15 * * * * TEAM_CONFIG_DIR="
check "cron librarian time has no leading zeros" has "$OUT" "5 4 * * * TEAM_CONFIG_DIR="
check "cron miner runs on day-of-week 0 without leading zeros" has "$OUT" "9 5 * * 0 TEAM_CONFIG_DIR="
check "cron miner line names team-miner" has "$OUT" "bash -lc '$BIN/team-miner'"
check "cron gc runs daily at 04:30" has "$OUT" "30 4 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR /usr/bin/env bash -lc '$BIN/team-dispatch --gc'"
cfg '. + {scheduler: "cron", dispatch_every_minutes: 60}'
run "$SCHEDULE" print
check "cron hourly" has "$OUT" "0 * * * * TEAM_CONFIG_DIR="
cfg '. + {scheduler: "cron", dispatch_every_minutes: 120}'
run "$SCHEDULE" print
check "cron every 2 hours" has "$OUT" "0 */2 * * * TEAM_CONFIG_DIR="
cfg '. + {scheduler: "cron", dispatch_every_minutes: 7}'
run "$SCHEDULE" print
check "cron cannot express 7 minutes" eq "$RC" 2
check "cron limit names the key" has "$ERR" "dispatch_every_minutes"
cfg '. + {scheduler: "cron", dispatch_every_minutes: 90}'
run "$SCHEDULE" print
check "cron cannot express 90 minutes" eq "$RC" 2

echo "-- scheduler auto"
fresh
cfg '.'
FAKE_UNAME=Darwin run "$SCHEDULE" print
check "auto picks launchd on Darwin" has "$OUT" "dev.do-no-work.team-dispatch"
check "auto says which scheduler it chose" has "$ERR" "launchd (auto)"
check "auto on Darwin does not probe systemd" eq "$(calls systemctl)" ""
run "$SCHEDULE" print
check "auto picks systemd when systemctl --user answers" eq "$OUT" "$(expected_systemd 10 02:30)"
check "auto says systemd" has "$ERR" "systemd (auto)"
check "auto probes the user manager" has "$(cat "$FAKE_LOG")" "systemctl --user show-environment"
FAKE_SYSTEMCTL_PROBE_RC=1 run "$SCHEDULE" print
check "auto falls back to cron when systemctl --user does not answer" has "$OUT" "*/10 * * * * TEAM_CONFIG_DIR="
check "auto says cron" has "$ERR" "cron (auto)"
check "auto on Linux and macOS use the same intervals" \
  eq "$(FAKE_UNAME=Darwin "$SCHEDULE" print 2>/dev/null | grep -c '<integer>600</integer>')" 1

echo "-- path safety"
fresh
cfg '. + {scheduler: "systemd"}'
mkdir -p "$TMP/cfg dir"
cp "$TEAM_CONFIG_DIR/config.json" "$TMP/cfg dir/config.json"
TEAM_CONFIG_DIR="$TMP/cfg dir" run "$SCHEDULE" print
check "config dir with a space is refused" eq "$RC" 2
check "config dir refusal names the variable" has "$ERR" "TEAM_CONFIG_DIR"
mkdir -p "$TMP/cfg'q"
cp "$TEAM_CONFIG_DIR/config.json" "$TMP/cfg'q/config.json"
TEAM_CONFIG_DIR="$TMP/cfg'q" run "$SCHEDULE" print
check "config dir with a quote is refused" eq "$RC" 2
mkdir -p "$TMP/rel"
cp "$TEAM_CONFIG_DIR/config.json" "$TMP/rel/config.json"
(cd "$TMP" && TEAM_CONFIG_DIR=rel "$SCHEDULE" print >/dev/null 2>"$TMP/err") && RC=0 || RC=$?
check "relative config dir is refused" eq "$RC" 2
check "relative config dir refusal says absolute" has "$(cat "$TMP/err")" "absolute"

echo "-- install systemd"
fresh
cfg '. + {scheduler: "systemd"}'
FAKE_LINGER=no run "$SCHEDULE" install
check "install systemd exits 0" eq "$RC" 0
check "install writes exactly eight units" eq "$(files_under "$UNIT_DIR" | wc -l | tr -d ' ')" 8
check "dispatch timer file has the expected text" \
  eq "$(cat "$UNIT_DIR/dnw-team-dispatch.timer")" "$(unit_block dnw-team-dispatch.timer)"
check "librarian service file has the expected text" \
  eq "$(cat "$UNIT_DIR/dnw-team-librarian.service")" "$(unit_block dnw-team-librarian.service)"
check "miner timer file has the expected text" \
  eq "$(cat "$UNIT_DIR/dnw-team-miner.timer")" "$(unit_block dnw-team-miner.timer)"
check "miner service file has the expected text" \
  eq "$(cat "$UNIT_DIR/dnw-team-miner.service")" "$(unit_block dnw-team-miner.service)"
check "gc timer file has the expected text" \
  eq "$(cat "$UNIT_DIR/dnw-team-gc.timer")" "$(unit_block dnw-team-gc.timer)"
check "gc service runs team-dispatch --gc" \
  has "$(cat "$UNIT_DIR/dnw-team-gc.service")" "ExecStart=/usr/bin/env bash -lc '$BIN/team-dispatch --gc'"
check "gc service keeps the default kill mode" lacks "$(cat "$UNIT_DIR/dnw-team-gc.service")" "KillMode"
check "systemctl is called with daemon-reload then enable --now" \
  eq "$(calls systemctl)" "systemctl --user daemon-reload
systemctl --user enable --now dnw-team-dispatch.timer dnw-team-librarian.timer dnw-team-miner.timer dnw-team-gc.timer"
check "every systemctl call is per user" eq "$(calls systemctl | grep -vc '^systemctl --user ')" 0
check "missing linger prints the hint" has "$ERR" 'loginctl enable-linger'
check "the linger command is never run" lacks "$(calls loginctl)" "enable-linger"
before="$(cat "$UNIT_DIR"/* | cksum)"
FAKE_LINGER=yes run "$SCHEDULE" install
check "enabled linger prints no hint" lacks "$ERR" "enable-linger"
check "install is idempotent: units unchanged" eq "$(cat "$UNIT_DIR"/* | cksum)" "$before"
check "install is idempotent: still eight files" eq "$(files_under "$UNIT_DIR" | wc -l | tr -d ' ')" 8
check "install reports unchanged units on rerun" has "$OUT" "unchanged"
check "install rerun repeats the same systemctl calls" \
  eq "$(calls systemctl | wc -l | tr -d ' ')" 4

echo "-- install systemd: a host that has the first two timers"
fresh
cfg '. + {scheduler: "systemd"}'
FAKE_LINGER=yes "$SCHEDULE" install >/dev/null 2>&1
rm -f "$UNIT_DIR/dnw-team-miner.service" "$UNIT_DIR/dnw-team-miner.timer"
old_units="$(cat "$UNIT_DIR"/dnw-team-dispatch.* "$UNIT_DIR"/dnw-team-librarian.* | cksum)"
: >"$FAKE_LOG"
FAKE_LINGER=yes run "$SCHEDULE" install
check "adding the miner exits 0" eq "$RC" 0
check "the other units are reported unchanged" eq "$(printf '%s\n' "$OUT" | grep -c '^unchanged ')" 6
check "the two miner units are written" eq "$(printf '%s\n' "$OUT" | grep -c '^wrote .*dnw-team-miner')" 2
check "eight units are back" eq "$(files_under "$UNIT_DIR" | wc -l | tr -d ' ')" 8
check "the dispatch and librarian files did not change" \
  eq "$(cat "$UNIT_DIR"/dnw-team-dispatch.* "$UNIT_DIR"/dnw-team-librarian.* | cksum)" "$old_units"
check "enable --now names the miner timer" \
  has "$(calls systemctl)" "enable --now dnw-team-dispatch.timer dnw-team-librarian.timer dnw-team-miner.timer dnw-team-gc.timer"

echo "-- install systemd: a host installed before the gc timer"
fresh
cfg '. + {scheduler: "systemd"}'
FAKE_LINGER=yes "$SCHEDULE" install >/dev/null 2>&1
rm -f "$UNIT_DIR/dnw-team-gc.service" "$UNIT_DIR/dnw-team-gc.timer"
FAKE_LINGER=yes run "$SCHEDULE" install
check "adding the gc timer exits 0" eq "$RC" 0
check "the two gc units are written" eq "$(printf '%s\n' "$OUT" | grep -c '^wrote .*dnw-team-gc')" 2
check "the gc timer is enabled" has "$(calls systemctl)" "dnw-team-gc.timer"

echo "-- install systemd: failures"
fresh
cfg '. + {scheduler: "systemd"}'
mv "$BIN/team-librarian" "$BIN/team-librarian.off"
run "$SCHEDULE" install
check "install refuses when team-librarian is missing" eq "$RC" 1
check "the missing script is named" has "$ERR" "$BIN/team-librarian"
check "nothing is written when a script is missing" eq "$(files_under "$HOME")" ""
check "nothing is enabled when a script is missing" eq "$(calls systemctl)" ""
mv "$BIN/team-librarian.off" "$BIN/team-librarian"
mv "$BIN/team-miner" "$BIN/team-miner.off"
run "$SCHEDULE" install
check "install refuses when team-miner is missing" eq "$RC" 1
check "the missing miner script is named" has "$ERR" "$BIN/team-miner"
check "nothing is written when team-miner is missing" eq "$(files_under "$HOME")" ""
check "nothing is enabled when team-miner is missing" eq "$(calls systemctl)" ""
mv "$BIN/team-miner.off" "$BIN/team-miner"
FAKE_SYSTEMCTL_RC=1 run "$SCHEDULE" install
check "a failing systemctl fails the install" eq "$RC" 1
check "the failing call is named" has "$ERR" "daemon-reload"

echo "-- status and remove systemd"
fresh
cfg '. + {scheduler: "systemd"}'
FAKE_LINGER=yes "$SCHEDULE" install >/dev/null 2>&1
: >"$FAKE_LOG"
FAKE_LINGER=no run "$SCHEDULE" status
check "status exits 0" eq "$RC" 0
check "status shows the timer table" has "$OUT" "FAKE-TIMER-TABLE"
check "status lists the dnw-team timers" has "$(calls systemctl)" "list-timers dnw-team-*"
check "status hints at linger" has "$ERR" "enable-linger"
: >"$FAKE_LOG"
run "$SCHEDULE" remove
check "remove exits 0" eq "$RC" 0
check "remove disables each timer, then reloads" \
  eq "$(calls systemctl)" "systemctl --user disable --now dnw-team-dispatch.timer
systemctl --user disable --now dnw-team-librarian.timer
systemctl --user disable --now dnw-team-miner.timer
systemctl --user disable --now dnw-team-gc.timer
systemctl --user daemon-reload"
check "remove deletes the unit files" eq "$(files_under "$UNIT_DIR")" ""
: >"$FAKE_LOG"
run "$SCHEDULE" remove
check "remove when nothing is installed exits 0" eq "$RC" 0
check "remove when nothing is installed says so" has "$OUT" "nothing to remove"
check "remove when nothing is installed calls nothing" eq "$(calls systemctl)" ""

echo "-- install launchd"
fresh
cfg '. + {scheduler: "launchd"}'
run "$SCHEDULE" install
check "install launchd exits 0" eq "$RC" 0
check "install writes four plists" \
  eq "$(files_under "$AGENT_DIR")" "$AGENT_DIR/dev.do-no-work.team-dispatch.plist
$AGENT_DIR/dev.do-no-work.team-gc.plist
$AGENT_DIR/dev.do-no-work.team-librarian.plist
$AGENT_DIR/dev.do-no-work.team-miner.plist"
check "dispatch plist has the expected text" eq "$(cat "$AGENT_DIR/dev.do-no-work.team-dispatch.plist")" "$(dispatch_plist 10)"
check "librarian plist has the expected text" eq "$(cat "$AGENT_DIR/dev.do-no-work.team-librarian.plist")" "$(librarian_plist 2 30)"
check "miner plist has the expected text" eq "$(cat "$AGENT_DIR/dev.do-no-work.team-miner.plist")" "$(miner_plist 3 30)"
check "gc plist has the expected text" eq "$(cat "$AGENT_DIR/dev.do-no-work.team-gc.plist")" "$(gc_plist)"
check "gc plist is valid" lint_plist "$AGENT_DIR/dev.do-no-work.team-gc.plist"
check "dispatch plist is valid" lint_plist "$AGENT_DIR/dev.do-no-work.team-dispatch.plist"
check "librarian plist is valid" lint_plist "$AGENT_DIR/dev.do-no-work.team-librarian.plist"
check "miner plist is valid" lint_plist "$AGENT_DIR/dev.do-no-work.team-miner.plist"
check "the log directory exists for launchd" test -d "$TEAM_STATE_DIR"
check "bootstrap is called for each plist in the user domain" \
  eq "$(calls launchctl | grep '^launchctl bootstrap')" "launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-dispatch.plist
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-librarian.plist
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-miner.plist
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-gc.plist"
check "a first install boots nothing out" eq "$(calls launchctl | grep -c '^launchctl bootout')" 0
check "install launchd runs no systemctl" eq "$(calls systemctl)" ""
before="$(cat "$AGENT_DIR"/* | cksum)"
: >"$FAKE_LOG"
run "$SCHEDULE" install
check "launchd rerun exits 0" eq "$RC" 0
check "launchd rerun keeps the plists" eq "$(cat "$AGENT_DIR"/* | cksum)" "$before"
check "launchd rerun boots out the loaded agents before bootstrapping" \
  eq "$(calls launchctl | grep -E '^launchctl (bootout|bootstrap)')" "launchctl bootout gui/$UIDN/dev.do-no-work.team-dispatch
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-dispatch.plist
launchctl bootout gui/$UIDN/dev.do-no-work.team-librarian
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-librarian.plist
launchctl bootout gui/$UIDN/dev.do-no-work.team-miner
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-miner.plist
launchctl bootout gui/$UIDN/dev.do-no-work.team-gc
launchctl bootstrap gui/$UIDN $AGENT_DIR/dev.do-no-work.team-gc.plist"
: >"$FAKE_LOG"
run "$SCHEDULE" status
check "status reports all four agents loaded" eq "$(printf '%s\n' "$OUT" | grep -c ': loaded')" 4
: >"$FAKE_LOG"
run "$SCHEDULE" remove
check "remove launchd exits 0" eq "$RC" 0
check "remove boots out all four agents" \
  eq "$(calls launchctl | grep '^launchctl bootout')" "launchctl bootout gui/$UIDN/dev.do-no-work.team-dispatch
launchctl bootout gui/$UIDN/dev.do-no-work.team-librarian
launchctl bootout gui/$UIDN/dev.do-no-work.team-miner
launchctl bootout gui/$UIDN/dev.do-no-work.team-gc"
check "remove deletes the plists" eq "$(files_under "$AGENT_DIR")" ""
: >"$FAKE_LOG"
run "$SCHEDULE" remove
check "second remove exits 0" eq "$RC" 0
check "second remove boots nothing out" eq "$(calls launchctl | grep -c '^launchctl bootout')" 0
run "$SCHEDULE" status
check "status reports all four agents not loaded" eq "$(printf '%s\n' "$OUT" | grep -c 'not loaded')" 4

echo "-- install launchd: failures"
fresh
cfg '. + {scheduler: "launchd"}'
FAKE_BOOTSTRAP_RC=5 run "$SCHEDULE" install
check "a failing bootstrap fails the install" eq "$RC" 1
check "the failing agent is named" has "$ERR" "dev.do-no-work.team-dispatch"
check "launchctl output is not swallowed" has "$ERR" "Bootstrap failed"
fresh
mv "$BIN/team-miner" "$BIN/team-miner.off"
run "$SCHEDULE" install
check "launchd install refuses when team-miner is missing" eq "$RC" 1
check "launchd refusal names the missing miner script" has "$ERR" "$BIN/team-miner"
check "launchd refusal writes no plist" eq "$(files_under "$HOME")" ""
check "launchd refusal bootstraps nothing" eq "$(calls launchctl | grep -c '^launchctl bootstrap')" 0
mv "$BIN/team-miner.off" "$BIN/team-miner"

echo "-- cron"
fresh
cfg '. + {scheduler: "cron"}'
run "$SCHEDULE" install
check "install cron exits 0" eq "$RC" 0
check "install cron prints the crontab lines" has "$OUT" "30 2 * * * TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR"
check "install cron prints the weekly miner line" has "$OUT" "30 3 * * 0 TEAM_CONFIG_DIR=$TEAM_CONFIG_DIR"
check "install cron says it does not edit the crontab" has "$ERR" "never edits the crontab"
check "install cron writes no files" eq "$(files_under "$HOME")" ""
check "install cron leaves the crontab alone" test ! -e "$FAKE_INVOKED"
mv "$BIN/team-miner" "$BIN/team-miner.off"
run "$SCHEDULE" install
check "cron install refuses when team-miner is missing" eq "$RC" 1
check "cron refusal names the missing miner script" has "$ERR" "$BIN/team-miner"
check "cron refusal prints no crontab line" eq "$OUT" ""
mv "$BIN/team-miner.off" "$BIN/team-miner"
run "$SCHEDULE" remove
check "remove cron exits 0" eq "$RC" 0
check "remove cron tells the owner to edit the crontab" has "$OUT" "crontab"
run "$SCHEDULE" status
check "status cron exits 0" eq "$RC" 0
check "status cron says cron is not managed" has "$OUT" "not managed"
check "cron subcommands never touch the crontab" test ! -e "$FAKE_INVOKED"
check "cron subcommands call no service manager" eq "$(cat "$FAKE_LOG")" ""

echo "-- one config, three hosts"
fresh
cfg '. + {dispatch_every_minutes: 20}'
linux="$("$SCHEDULE" print 2>/dev/null)"
mac="$(FAKE_UNAME=Darwin "$SCHEDULE" print 2>/dev/null)"
check "linux gets 20 minute systemd units" has "$linux" "OnUnitActiveSec=20min"
check "macOS gets the same 20 minutes as a launchd interval" has "$mac" "<integer>1200</integer>"

check "gh and claude were never invoked" test ! -e "$FAKE_INVOKED"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
