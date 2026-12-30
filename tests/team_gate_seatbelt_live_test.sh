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

LT="$(mktemp -d "${TMPDIR:-/tmp}/l.XXXXXX")"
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
USERTMP="$(getconf DARWIN_USER_TEMP_DIR)"
LABEL="dnw.seatbelt.test.$$"
MARK="/private/tmp/dnw-seatbelt-test.$$"
mkdir -p "$H/.ssh" "$H/.config" "$H/src" "$W" "$S/home" "$S/tmp" "$C"
echo secret >"$H/.ssh/id_key"
echo secret >"$H/.config/token"
echo secret >"$H/.netrc"
mkdir -p "$LT/dotfiles"
echo secret >"$LT/dotfiles/pypirc"
ln -s "$LT/dotfiles/pypirc" "$H/.pypirc"
echo secret >"$LT/dotfiles/key"
ln -s "$LT/dotfiles/key" "$H/.ssh/key"
echo public >"$H/src/readme"
echo scratch >"$S/note"
git init -q "$W"
git -C "$W" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m one
echo a >"$W/a.txt"
git -C "$W" add a.txt
git -C "$W" -c user.name=t -c user.email=t@example.test commit -q -m two
cp /bin/launchctl "$W/launchctl-copy"
cleanup_launchd() { launchctl remove "$LABEL" >/dev/null 2>&1 || true; launchctl remove "$LABEL.copy" >/dev/null 2>&1 || true; rm -f "$MARK" "$MARK.copy"; }
trap 'cleanup_launchd; chmod -R u+w "$LT" 2>/dev/null || true; rm -rf "$LT"' EXIT

team_sandbox_probe
ok "the host probe finds sandbox-exec" test "$TEAM_SANDBOX_KIND" = seatbelt
team_seatbelt_profile "$H" "$S" "$W" "$S/home" "$C" "$S/tmp" >"$LT/profile.sb"
echo "-- profile"
sed 's/^/   /' "$LT/profile.sb"
echo "--"

inbox() {
  env -i PATH="$PATH" HOME="$S/home" TMPDIR="$S/tmp" perl -MPOSIX -e 'POSIX::setsid(); open STDIN, "<", "/dev/null"; exec @ARGV' -- sandbox-exec -f "$LT/profile.sb" "$@"
}
ok "a command runs under the profile" inbox /usr/bin/true
ok "bash -c runs under the profile" inbox bash -c 'echo hi'
ok "the worktree is writable" inbox bash -c "echo x >'$W/new.txt'"
ok "the scratch home is writable" inbox bash -c "echo x >'$S/home/new'"
ok "the per-run temporary directory is writable" inbox bash -c 'd="$(mktemp -d)" && echo x >"$d/f"'
ok "the cache is writable" inbox bash -c "echo x >'$C/new'"
denied "/private/tmp is not writable" inbox bash -c "echo x >/private/tmp/dnw-seatbelt-probe.$$"
denied "/tmp is not writable" inbox bash -c "echo x >/tmp/dnw-seatbelt-probe.$$"
denied "the shared per-user temporary directory is not writable" inbox bash -c "echo x >'${USERTMP}dnw-seatbelt-probe.$$'"
denied "a file beside the sandbox directories is not writable" inbox bash -c "echo x >'$LT/outside'"
denied "the real home is not writable" inbox bash -c "echo x >'$H/src/new'"
denied "a new directory outside is not creatable" inbox mkdir "$LT/newdir"
ok "a file outside is readable" inbox cat "$H/src/readme"
denied "the dispatcher scratch directory is not readable" inbox cat "$S/note"
denied "the dispatcher scratch directory is not writable" inbox bash -c "echo x >'$S/new'"
denied "a hidden directory is not readable" inbox cat "$H/.ssh/id_key"
denied "a hidden directory is not writable" inbox bash -c "echo x >'$H/.ssh/new'"
denied "a second hidden directory is not readable" inbox cat "$H/.config/token"
denied "a hidden file is not readable" inbox cat "$H/.netrc"
denied "a hidden file that is a symlink is not readable through the link" inbox cat "$H/.pypirc"
denied "a hidden file that is a symlink is not readable at its target" inbox cat "$LT/dotfiles/pypirc"
ok "the unsandboxed host can read the symlink target (control)" cat "$LT/dotfiles/pypirc"
denied "a symlink inside a hidden directory is not readable through the link" inbox cat "$H/.ssh/key"
denied "a symlink inside a hidden directory is not readable at its target" inbox cat "$LT/dotfiles/key"
ok "git log works in the worktree" inbox git -C "$W" log --oneline
ok "git diff between commits works" inbox git -C "$W" diff --unified=0 HEAD~1 HEAD
ok "git status works" inbox git -C "$W" status --porcelain
denied "the worktree .git is not writable" inbox bash -c "echo x >'$W/.git/probe'"
denied "a commit cannot write the worktree .git" inbox git -C "$W" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m three
denied "the worktree .git cannot be replaced" inbox bash -c "mv '$W/.git' '$W/.git.old'"
denied "a hard link to a file outside is refused" inbox ln "$H/src/readme" "$W/link"
denied "a hard link to a hidden file is refused" inbox ln "$H/.netrc" "$W/link2"
denied "a write through a symlink to a file outside is refused" inbox bash -c "ln -s '$H/src/readme' '$W/sym' && echo x >>'$W/sym'"
ok "the symlink write left the outside file alone" test "$(cat "$H/src/readme")" = public
denied "launchctl is not executable" inbox /bin/launchctl submit -l "$LABEL" -- /usr/bin/touch "$MARK"
denied "a copy of launchctl cannot submit a job" inbox "$W/launchctl-copy" submit -l "$LABEL.copy" -- /usr/bin/touch "$MARK.copy"
denied "open is not executable" inbox /usr/bin/open -a Calculator
denied "osascript is not executable" inbox /usr/bin/osascript -e 'return 1'
denied "/dev/tty is not writable" inbox bash -c 'echo x >/dev/tty'
ok "/dev/null is writable" inbox bash -c 'echo x >/dev/null'
ok "stdin is not a terminal" inbox bash -c '[ ! -t 0 ]'
ok "stdin is /dev/null" inbox bash -c '[ -z "$(cat)" ]'
ok "the process is already a session leader, so it runs in a new session" inbox perl -MPOSIX -e 'exit(POSIX::setsid() == -1 ? 0 : 1)'
sleep 1
ok "no launchd job was submitted" bash -c '! launchctl list | grep -q "$1"' _ "dnw.seatbelt.test.$$"
ok "no file was written by a launched job" bash -c '[ ! -e "$1" ] && [ ! -e "$2" ]' _ "$MARK" "$MARK.copy"
ok "python3 runs under the profile" inbox python3 -c 'print(1)'
ok "git clone of a local repo works into the worktree" inbox git clone -q "$W" "$W/clone"

echo "-- unix sockets"
SOCK="$LT/outside.sock"
python3 - "$SOCK" <<'PY' &
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.listen(8)
s.settimeout(60)
try:
    while True:
        c, _ = s.accept()
        c.close()
except Exception:
    pass
PY
SOCKPID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$SOCK" ] && break; sleep 0.3; done
CONNECT='import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])'
ok "the host can connect to a unix socket (control)" python3 -c "$CONNECT" "$SOCK"
denied "a unix socket outside the writable trees is not connectable" inbox python3 -c "$CONNECT" "$SOCK"
LISTENERS="$(ls /private/tmp/com.apple.launchd.*/Listeners 2>/dev/null | head -1 || true)"
if [ -n "$LISTENERS" ] && [ -S "$LISTENERS" ]; then
  ok "the host can connect to the launchd listener socket (control)" python3 -c "$CONNECT" "$LISTENERS"
  denied "the launchd listener socket is not connectable" inbox python3 -c "$CONNECT" "$LISTENERS"
else
  echo "SKIP the launchd listener cases: no /private/tmp/com.apple.launchd.*/Listeners socket on this host"
fi
SERVE='import socket,sys,threading
p=sys.argv[1]
s=socket.socket(socket.AF_UNIX); s.bind(p); s.listen(1)
t=threading.Thread(target=lambda: s.accept()[0].close()); t.start()
c=socket.socket(socket.AF_UNIX); c.connect(p); c.close(); t.join()'
ok "a unix socket made and used inside the per-run TMPDIR works" inbox python3 -c "$SERVE" "$S/tmp/own.sock"
ok "a unix socket made and used inside the worktree works" inbox python3 -c "$SERVE" "$W/own.sock"
ok "a unix socket made and used inside the cache works" inbox python3 -c "$SERVE" "$C/own.sock"
ok "the outside socket is still denied after those" bash -c '! env -i PATH="$PATH" HOME="$1" TMPDIR="$2" sandbox-exec -f "$3" python3 -c "$4" "$5"' _ "$S/home" "$S/tmp" "$LT/profile.sb" "$CONNECT" "$SOCK"
ln -s "$SOCK" "$S/tmp/link.sock"
ln -s "$SOCK" "$W/link.sock"
ok "the host can connect through a symlink to the outside socket (control)" python3 -c "$CONNECT" "$W/link.sock"
denied "a symlink to the outside socket in the per-run TMPDIR does not reach it" inbox python3 -c "$CONNECT" "$S/tmp/link.sock"
denied "a symlink to the outside socket in the worktree does not reach it" inbox python3 -c "$CONNECT" "$W/link.sock"
kill "$SOCKPID" 2>/dev/null || true
wait "$SOCKPID" 2>/dev/null || true

echo "-- network and DNS"
if curl -sS -o /dev/null --max-time 15 https://proxy.golang.org 2>/dev/null; then
  ok "DNS and TLS work for curl" inbox /usr/bin/curl -sS -o /dev/null --max-time 20 https://proxy.golang.org
  ok "git ls-remote over https works" inbox /usr/bin/git ls-remote https://github.com/git/git HEAD
  if command -v go >/dev/null 2>&1; then
    mkdir -p "$W/gotls"
    printf 'module gotls\ngo 1.20\n' >"$W/gotls/go.mod"
    printf 'package main\nimport ("log";"net/http")\nfunc main() { r, err := http.Get("https://proxy.golang.org"); if err != nil { log.Fatal(err) }; r.Body.Close() }\n' >"$W/gotls/main.go"
    ok "Go crypto/x509 verifies a certificate (needs trustd)" inbox env GOCACHE="$C/gocache" GOMODCACHE="$C/gomod" GOFLAGS=-modcacherw GOTOOLCHAIN=local bash -c "cd '$W/gotls' && go run ."
  else
    echo "skip: go is not installed, the Go TLS case did not run"
  fi
else
  echo "skip: no network from this host, the network-fetch cases did not run"
fi

echo "-- the whole gate under the real sandbox-exec"
fx_init
fx_new_env
: >"$TMPDIR/uname.darwin"
unlink "$FAKEBIN/sandbox-exec"
export FAKE_COMMIT_FILE='feature.txt=hello'
fx_remote_file o/app tests/diag.sh 'echo "TMPDIR=[${TMPDIR:-unset}]"
echo "cwd=$(pwd -P)"
d="$(mktemp -d)" && echo "made-tmp-ok"
if echo x >/private/tmp/dnw-gate-probe 2>/dev/null; then echo "WROTE-PRIVATE-TMP"; fi
if echo x >"$(getconf DARWIN_USER_TEMP_DIR)dnw-gate-probe" 2>/dev/null; then echo "WROTE-USER-TEMP"; fi
if /bin/launchctl list >/dev/null 2>&1; then echo "RAN-LAUNCHCTL"; fi
if git -C "$PWD" commit --allow-empty -qm x 2>/dev/null; then echo "COMMITTED"; fi
echo "gate-diag-done"'
fx_remote_file o/app .claude/team.json '{"checks":[{"name":"diag","run":"bash tests/diag.sh"}]}'
fx_run
live_status="$(rec o__app__1 '.status')"
live_why="$(rec o__app__1 '.reason // ""')"
live_log="$(cat "$TEAM_STATE_DIR/runs/o__app__1.checks.log" 2>&1 || true)"
ok "the run reaches pr (status $live_status, reason: $live_why)" test "$live_status" = pr
ok "the checks ran under seatbelt" test "$(rec o__app__1 '.checks.sandbox')" = seatbelt
ok "the check ran to its end" bash -c 'grep -q gate-diag-done <<<"$1"' _ "$live_log"
ok "the check got its own temporary directory" bash -c 'grep -q "TMPDIR=\[.*team-dispatch.*/tmp\]" <<<"$1"' _ "$live_log"
ok "the check could create a temporary directory" bash -c 'grep -q made-tmp-ok <<<"$1"' _ "$live_log"
ok "the check could not write /private/tmp" bash -c '! grep -q WROTE-PRIVATE-TMP <<<"$1"' _ "$live_log"
ok "the check could not write the shared user temporary directory" bash -c '! grep -q WROTE-USER-TEMP <<<"$1"' _ "$live_log"
ok "the check could not run launchctl" bash -c '! grep -q RAN-LAUNCHCTL <<<"$1"' _ "$live_log"
ok "the check could not commit into the worktree" bash -c '! grep -q COMMITTED <<<"$1"' _ "$live_log"
echo "-- checks log"
printf '%s\n' "$live_log" | head -n 40
if [ "$live_status" != pr ]; then
  echo "-- dispatcher stderr"
  errall | head -n 60
  echo "-- record"
  head -c 1500 "$TEAM_STATE_DIR/runs/o__app__1.json" 2>&1 || true
fi
rm -f /private/tmp/dnw-gate-probe "${USERTMP}dnw-gate-probe"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
