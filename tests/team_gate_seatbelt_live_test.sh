#!/bin/bash
# shellcheck disable=SC2016 # check commands hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=bin/team-lib.sh
. "$REPO/bin/team-lib.sh"

pass=0
fail=0
if [ "$(uname -s)" != Darwin ] || ! command -v sandbox-exec >/dev/null 2>&1; then
  echo "skip: needs macOS with sandbox-exec"
  echo "$pass passed, $fail failed"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'trash_dir "$TMP"' EXIT
trash_dir() { chmod -R u+w "$1" 2>/dev/null || true; rm -rf "$1"; }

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

H="$TMP/home"
W="$TMP/wt"
S="$TMP/scratch"
C="$TMP/cache"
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
team_seatbelt_profile "$H" "$W" "$S/home" "$C" "${TMPDIR:-/tmp}" >"$TMP/profile.sb"
echo "-- profile"
sed 's/^/   /' "$TMP/profile.sb"
echo "--"

inbox() { env -i PATH="$PATH" HOME="$S/home" TMPDIR="${TMPDIR:-/tmp}" sandbox-exec -f "$TMP/profile.sb" "$@"; }
ok "a command runs under the profile" inbox /usr/bin/true
ok "bash -c runs under the profile" inbox bash -c 'echo hi'
ok "the worktree is writable" inbox bash -c "echo x >'$W/new.txt'"
ok "the scratch home is writable" inbox bash -c "echo x >'$S/home/new'"
ok "the cache is writable" inbox bash -c "echo x >'$C/new'"
ok "the temporary directory is writable" inbox bash -c 'd="$(mktemp -d)" && echo x >"$d/f"'
denied "a file outside is not writable" inbox bash -c "echo x >'$H/src/new'"
ok "a file outside is readable" inbox cat "$H/src/readme"
denied "a hidden directory is not readable" inbox cat "$H/.ssh/id_key"
denied "a hidden directory is not writable" inbox bash -c "echo x >'$H/.ssh/new'"
denied "a second hidden directory is not readable" inbox cat "$H/.config/token"
denied "a hidden file is not readable" inbox cat "$H/.netrc"
ok "git log works in the worktree" inbox git -C "$W" log --oneline
ok "git diff between commits works" inbox git -C "$W" diff --unified=0 HEAD~1 HEAD
ok "git status works" inbox git -C "$W" status --porcelain
ok "a commit works in the worktree" inbox git -C "$W" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m three

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
