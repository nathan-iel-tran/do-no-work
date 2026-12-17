#!/bin/bash
# shellcheck disable=SC2016 # check commands hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
# shellcheck source=bin/team-lib.sh
. "$REPO/bin/team-lib.sh"

if [ "$(uname -s)" != Darwin ] || ! command -v sandbox-exec >/dev/null 2>&1; then
  echo "skip: needs macOS with sandbox-exec"
  echo "$pass passed, $fail failed"
  exit 0
fi

LT="$(mktemp -d)"
trap 'chmod -R u+w "$LT" 2>/dev/null || true; rm -rf "$LT"' EXIT

ok() {
  local name="$1"
  shift
  local out
  if out="$("$@" 2>&1)"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
    printf '%s\n' "$out" | head -n 8 | sed 's/^/     /'
  fi
}
denied() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    fail=$((fail + 1))
    echo "FAIL $name (the command succeeded)"
  else
    pass=$((pass + 1))
    echo "ok   $name"
  fi
}

H="$LT/home"
W="$LT/wt"
S="$LT/scratch"
C="$LT/cache"
mkdir -p "$H/.ssh" "$H/.config" "$H/src" "$W" "$S/home" "$C"
echo secret >"$H/.ssh/id_key"
echo secret >"$H/.config/token"
echo secret >"$H/.netrc"
echo public >"$H/src/readme"
git init -q "$W"
git -C "$W" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m one
echo a >"$W/a.txt"
git -C "$W" add a.txt
git -C "$W" -c user.name=t -c user.email=t@example.test commit -q -m two

team_sandbox_probe
ok "the host probe finds sandbox-exec" test "$TEAM_SANDBOX_KIND" = seatbelt
team_seatbelt_profile "$H" "$W" "$S/home" "$C" "${TMPDIR:-/tmp}" >"$LT/profile.sb"
echo "-- profile"
sed 's/^/   /' "$LT/profile.sb"
echo "--"

inbox() { env -i PATH="$PATH" HOME="$S/home" TMPDIR="${TMPDIR:-/tmp}" sandbox-exec -f "$LT/profile.sb" "$@"; }
ok "a command runs under the profile" inbox /usr/bin/true
ok "bash -c runs under the profile" inbox bash -c 'echo hi'
ok "the worktree is writable" inbox bash -c "echo x >'$W/new.txt'"
ok "the scratch home is writable" inbox bash -c "echo x >'$S/home/new'"
ok "the cache is writable" inbox bash -c "echo x >'$C/new'"
ok "the temporary directory is writable" inbox bash -c 'd="$(mktemp -d)" && echo x >"$d/f"'
denied "a file outside is not writable" inbox bash -c "echo x >'$HOME/.dnw-seatbelt-probe'"
ok "a file outside is readable" inbox cat "$H/src/readme"
denied "a hidden directory is not readable" inbox cat "$H/.ssh/id_key"
denied "a hidden directory is not writable" inbox bash -c "echo x >'$H/.ssh/new'"
denied "a second hidden directory is not readable" inbox cat "$H/.config/token"
denied "a hidden file is not readable" inbox cat "$H/.netrc"
ok "git log works in the worktree" inbox git -C "$W" log --oneline
ok "git diff between commits works" inbox git -C "$W" diff --unified=0 HEAD~1 HEAD
ok "git status works" inbox git -C "$W" status --porcelain
ok "a commit works in the worktree" inbox git -C "$W" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m three

echo "-- the whole gate under the real sandbox-exec"
fx_init
fx_new_env
: >"$TMPDIR/uname.darwin"
unlink "$FAKEBIN/sandbox-exec"
export FAKE_COMMIT_FILE='feature.txt=hello'
fx_remote_file o/app tests/diag.sh 'echo "TMPDIR=[${TMPDIR:-unset}]"
env | sort | head -n 30
d="$(mktemp -d)"
echo "made $d"'
fx_remote_file o/app .claude/team.json '{"checks":[{"name":"diag","run":"bash tests/diag.sh"}]}'
fx_run
live_status="$(rec o__app__1 '.status')"
live_why="$(rec o__app__1 '.reason // ""')"
ok "the run reaches pr (status $live_status, reason: $live_why)" test "$live_status" = pr
ok "the checks ran under seatbelt" test "$(rec o__app__1 '.checks.sandbox')" = seatbelt
echo "-- checks log"
head -n 60 "$TEAM_STATE_DIR/runs/o__app__1.checks.log" 2>&1 || true
if [ "$live_status" != pr ]; then
  echo "-- checks log again"
  head -n 40 "$TEAM_STATE_DIR/runs/o__app__1.checks.log" 2>&1 || true
  echo "-- dispatcher stderr"
  errall | head -n 60
  echo "-- record"
  head -c 1500 "$TEAM_STATE_DIR/runs/o__app__1.json" 2>&1 || true
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
