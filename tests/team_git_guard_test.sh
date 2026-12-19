#!/bin/bash
# shellcheck disable=SC2016 # bash -c scripts and test inputs hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
KEY2=o__app__2
clone() { printf '%s' "$TEAM_STATE_DIR/repos/o/app"; }
baseline() { printf '%s' "$TEAM_STATE_DIR/gitcfg/o__app"; }
MARK=""
plant_fsmonitor() {
  MARK="$T/fsmonitor.marker"
  : >"$MARK"
  printf '#!/bin/bash\necho ran >>"%s"\nprintf "\\0"\n' "$MARK" >"$T/fsmonitor.sh"
  chmod +x "$T/fsmonitor.sh"
  git -C "$1" config core.fsmonitor "$T/fsmonitor.sh"
}
ran() { [ -s "$MARK" ]; }

echo "-- a planted core.fsmonitor in the clone cache is refused and never executed by the dispatcher"
fx_new_env
fx_run
check "the first run starts" eq "$(nclaude)" 1
check "no git config baseline is written: nothing the engineer can edit is trusted" test ! -e "$(baseline)"
plant_fsmonitor "$(clone)"
git -C "$(clone)" status --porcelain >/dev/null
check "control: plain git does run the planted fsmonitor" ran
: >"$MARK"
fx_issue o/app 2
tick --once o/app#2
check "the second run is refused" eq "$(rec $KEY2 '.status')" failed
check "the reason names the git config" has "$(rec $KEY2 '.reason')" 'git config'
check "the reason names the planted key" has "$(rec $KEY2 '.reason')" 'core.fsmonitor'
check "no second engineer started" eq "$(nclaude)" 1
check "the fsmonitor never ran" bash -c '! [ -s "$1" ]' _ "$MARK"

echo "-- an old baseline file is ignored"
fx_new_env
mkdir -p "$TEAM_STATE_DIR/gitcfg"
printf 'core.hookspath=/tmp/x\n' >"$(baseline)"
fx_run
check "a leftover baseline file changes nothing" eq "$(rec $KEY '.status')" pr

for entry in 'core.hooksPath /tmp/hooks' 'core.sshCommand /tmp/ssh' 'filter.x.clean /tmp/clean' 'diff.x.textconv /tmp/tc' 'alias.st /tmp/a' 'credential.helper /tmp/h' 'include.path /tmp/inc' 'url.https://evil/.insteadOf https://github.com/' 'remote.origin.pushurl /tmp/evil.git' 'remote.evil.url /tmp/evil.git' 'remote.origin.fetch +refs/heads/*:refs/remotes/evil/*'; do
  fx_new_env
  fx_run
  git -C "$(clone)" config --add "${entry%% *}" "${entry#* }"
  fx_issue o/app 2
  tick --once o/app#2
  check "a planted ${entry%% *} is refused" eq "$(rec $KEY2 '.status')" failed
done

echo "-- a handed-off worktree whose config gained an entry is not resumed"
fx_new_env
export FAKE_CLAUDE_MODE=handoff FAKE_PLANT_CONFIG='core.hooksPath /tmp/hooks'
fx_run
unset FAKE_CLAUDE_MODE FAKE_PLANT_CONFIG
check "the resume is refused" eq "$(rec $KEY '.status')" failed
check "the reason names the planted key" has "$(rec $KEY '.reason')" 'core.hookspath'
check "the engineer was not started again" eq "$(nclaude)" 1

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
