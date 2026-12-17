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
  printf '#!/bin/bash\n[ -n "${DNW_TEAM_ROLE:-}" ] || echo ran >>"%s"\nprintf "\\0"\n' "$MARK" >"$T/fsmonitor.sh"
  chmod +x "$T/fsmonitor.sh"
  git -C "$1" config core.fsmonitor "$T/fsmonitor.sh"
}
ran() { [ -s "$MARK" ]; }

echo "-- a planted core.fsmonitor in the clone cache is never executed by the dispatcher"
fx_new_env
fx_run
check "the first run records a baseline of the clone's git config" test -f "$(baseline)"
check "the baseline of a fresh clone is empty" eq "$(cat "$(baseline)")" ""
plant_fsmonitor "$(clone)"
git -C "$(clone)" status --porcelain >/dev/null
check "control: plain git does run the planted fsmonitor" ran
cp "$(baseline)" "$T/baseline.empty"
git -C "$(clone)" config --list --show-scope | awk -F'\t' '$1=="local" && $2 ~ /^core\.fsmonitor=/ {print $2}' >"$(baseline)"
: >"$MARK"
fx_issue o/app 2
FAKE_COMMIT_FILE='feature.txt=hello' tick --once o/app#2
wait_run $KEY2
tick
check "the owner accepted the entry: the next run starts" eq "$(rec $KEY2 '.status')" pr
check "fetch, worktree add and the gate never ran the fsmonitor" bash -c '! [ -s "$1" ]' _ "$MARK"

echo "-- the baseline is taken from the dispatcher's own clone before the engineer runs"
fx_new_env
export FAKE_BASELINE_COPY="$T/baseline.at-start" FAKE_PLANT_CONFIG='core.hooksPath /tmp/hooks'
fx_run
unset FAKE_BASELINE_COPY FAKE_PLANT_CONFIG
check "the baseline existed when the engineer started" test -f "$T/baseline.at-start"
check "and it was empty" eq "$(cat "$T/baseline.at-start")" ""
check "what the engineer planted is not in the baseline" eq "$(cat "$(baseline)")" ""

echo "-- a clone with no baseline is not trusted on first sight"
fx_new_env
fx_run
mv "$(baseline)" "$T/baseline.moved"
plant_fsmonitor "$(clone)"
: >"$MARK"
fx_issue o/app 2
tick --once o/app#2
check "a poisoned clone without a baseline is refused" eq "$(rec $KEY2 '.status')" failed
check "the reason says there is no baseline" has "$(rec $KEY2 '.reason')" 'no baseline'
check "the reason names the entry" has "$(rec $KEY2 '.reason')" 'core.fsmonitor'
check "the entry is not recorded as the baseline" test ! -e "$(baseline)"
check "no second engineer started" eq "$(nclaude)" 1
check "the fsmonitor never ran" bash -c '! [ -s "$1" ]' _ "$MARK"

echo "-- a clean clone whose baseline was lost is recorded again"
fx_new_env
fx_run
mv "$(baseline)" "$T/baseline.moved"
fx_issue o/app 2
tick --once o/app#2
wait_run $KEY2
tick
check "the run starts" eq "$(rec $KEY2 '.status')" pr
check "the baseline is written again and is empty" eq "$(cat "$(baseline)")" ""

echo "-- a changed clone config is refused before anything runs"
fx_new_env
fx_run
plant_fsmonitor "$(clone)"
: >"$MARK"
fx_issue o/app 2
tick --once o/app#2
check "the second run is refused" eq "$(rec $KEY2 '.status')" failed
check "the reason names the changed git config" has "$(rec $KEY2 '.reason')" 'git config'
check "the reason names the planted key" has "$(rec $KEY2 '.reason')" 'core.fsmonitor'
check "no second engineer started" eq "$(nclaude)" 1
check "the fsmonitor never ran" bash -c '! [ -s "$1" ]' _ "$MARK"
check "the baseline is not rewritten by the refusal" eq "$(cat "$(baseline)")" ""

for entry in 'core.hooksPath /tmp/hooks' 'core.sshCommand /tmp/ssh' 'filter.x.clean /tmp/clean' 'diff.x.textconv /tmp/tc' 'alias.st /tmp/a' 'credential.helper /tmp/h' 'include.path /tmp/inc'; do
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
