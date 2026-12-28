#!/bin/bash
set -uo pipefail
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

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
mkdir -p "$HOME" "$TEAM_CONFIG_DIR"

ENGINE="$TMP/engine/bin"
mkdir -p "$ENGINE"
cp "$REPO/bin/team-status" "$REPO/bin/team-schedule" "$REPO"/bin/team-*.sh "$ENGINE/"

runs_help() {
  local out rc
  out="$("$1" --help 2>&1)"
  rc=$?
  [ "$rc" -eq 0 ] && case "$out" in *"No such file"* | *"missing"*) false ;; *Usage:*) true ;; *) false ;; esac
}

for tool in team-status team-schedule; do
  L="$TMP/$tool-links"
  mkdir -p "$L/a" "$L/b"
  ln -s "$ENGINE/$tool" "$L/a/$tool"
  ln -s "../a/$tool" "$L/b/$tool-rel"
  ln -s "$L/b/$tool-rel" "$L/b/$tool-chain"
  check "$tool through an absolute link" runs_help "$L/a/$tool"
  check "$tool through a relative link" runs_help "$L/b/$tool-rel"
  check "$tool through a two-link chain" runs_help "$L/b/$tool-chain"
  check "$tool run directly" runs_help "$ENGINE/$tool"
done

L="$TMP/orphan"
mkdir -p "$L/real" "$L/link"
cp "$ENGINE/team-status" "$L/real/"
ln -s "$L/real/team-status" "$L/link/team-status"
out="$("$L/link/team-status" --help 2>&1)"
rc=$?
check "a missing lib fails loudly with the path tried" bash -c '[ "$1" -ne 0 ] && case "$2" in *"/real/team-lib.sh"*) true ;; *) false ;; esac' _ "$rc" "$out"

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
