#!/bin/bash
# shellcheck disable=SC2016 # the perl probe and the engineer command hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
PROBE='my ($name, $num) = @ARGV; my $p = fork; defined $p or exit 2; if (!$p) { kill $name, $$; sleep 3; exit 7 } waitpid($p, 0); exit((($? & 127) == $num) ? 0 : 1)'
probe_cmd() { printf "perl -e '%s' %s %s" "$PROBE" "$1" "$2"; }
result_of() { rec $KEY ".checks.results[] | select(.name == \"$1\") | .status"; }
signal_checks() {
  printf '{"checks":[{"name":"sigint","run":"x"},{"name":"sigquit","run":"x"},{"name":"sigpipe","run":"x"}]}'
}
write_probe_scripts() {
  local work="$FAKE/work-probe" name sig num
  git clone -q "$FAKE/remotes/o__app.git" "$work"
  mkdir -p "$work/.claude" "$work/scripts"
  for name in sigint:INT:2 sigquit:QUIT:3 sigpipe:PIPE:13; do
    IFS=: read -r name sig num <<<"$name"
    printf '#!/bin/bash\n%s\n' "$(probe_cmd "$sig" "$num")" >"$work/scripts/$name.sh"
    chmod +x "$work/scripts/$name.sh"
  done
  jq -c '.checks |= map(.run = "./scripts/\(.name).sh")' <<<"$(signal_checks)" >"$work/.claude/team.json"
  git -C "$work" add -A
  git -C "$work" commit -q -m "add signal probes"
  git -C "$work" push -q origin HEAD:main
  rm -rf "$work"
}
engineer_commits() { export FAKE_COMMIT_FILE="$1"; }
engineer_probe() {
  export FAKE_ENGINEER_CMD="r=''; for s in INT:2 QUIT:3 PIPE:13; do if perl -e '$PROBE' \${s%%:*} \${s##*:}; then r=\"\$r \${s%%:*}=dies\"; else r=\"\$r \${s%%:*}=survives\"; fi; done; echo \"\$r\" >\"\$FAKE/engineer.signals\"; pf=\"\${DNW_TEAM_IO%.io}.pid\"; until [ -s \"\$pf\" ]; do sleep 0.1; done; cat \"\$pf\" >\"\$FAKE/engineer.pidfile\"; echo \$PPID >\"\$FAKE/engineer.ppid\""
}
gate_world() {
  fx_new_env
  write_probe_scripts
  engineer_commits 'feature.txt=hello'
}

echo "-- a declared check can die of its own signal"
gate_world
fx_run
check "gate: the run reaches pr" eq "$(rec $KEY .status)" pr
check "gate: SIGINT kills the check" eq "$(result_of sigint)" pass
check "gate: SIGQUIT kills the check" eq "$(result_of sigquit)" pass
check "gate: SIGPIPE kills the check" eq "$(result_of sigpipe)" pass

echo "-- the same when the tick starts with the signals ignored"
gate_world
(
  trap '' INT QUIT PIPE
  fx_run
)
check "ignored parent: the run reaches pr" eq "$(rec $KEY .status)" pr
check "ignored parent: SIGINT kills the check" eq "$(result_of sigint)" pass
check "ignored parent: SIGQUIT kills the check" eq "$(result_of sigquit)" pass
check "ignored parent: SIGPIPE kills the check" eq "$(result_of sigpipe)" pass

echo "-- the engineer launch"
gate_world
engineer_probe
fx_run
check "engineer: INT, QUIT and PIPE all kill the engineer's own children" eq "$(cat "$FAKE/engineer.signals")" ' INT=dies QUIT=dies PIPE=dies'
check "engineer: the run still ends pr" eq "$(rec $KEY .status)" pr
check "engineer: the pid file is cleaned" test ! -e "$TEAM_STATE_DIR/runs/$KEY.pid"
check "engineer: the pid file held the team-run process that started claude" eq "$(cat "$FAKE/engineer.pidfile")" "$(cat "$FAKE/engineer.ppid")"
gate_world
engineer_probe
(
  trap '' INT QUIT PIPE
  fx_run
)
check "engineer, ignored parent: INT, QUIT and PIPE all kill the engineer's own children" eq "$(cat "$FAKE/engineer.signals")" ' INT=dies QUIT=dies PIPE=dies'

echo "-- run_bounded keeps its contract"
fx_new_env
helper() { bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; shift 3; rc=0; run_bounded "$@" || rc=$?; echo "rc=$rc"' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$@" 2>&1; }
check "times out with 124" has "$(helper 1 "$T/o" sleep 30)" 'rc=124'
check "returns the command's own status" has "$(helper 20 "$T/o" sh -c 'exit 4')" 'rc=4'
MARK="gate-signals-$$-$RANDOM"
no_marked_proc() { ! pgrep -f "$MARK" >/dev/null; }
helper 1 "$T/o" sh -c 'perl -e "sleep 60" "$0" & wait' "$MARK" >/dev/null
check "a timed-out command leaves no process behind" wait_for no_marked_proc
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
