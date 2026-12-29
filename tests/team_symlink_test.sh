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

for tool in team-status team-schedule; do
  L="$TMP/overlay-$tool"
  mkdir -p "$L/ov" "$L/bin"
  cp "$ENGINE/$tool" "$L/ov/"
  ln -s "$L/ov/$tool" "$L/bin/$tool"
  ln -s "$ENGINE/team-lib.sh" "$L/bin/team-lib.sh"
  check "$tool overlay link finds the lib beside the link" runs_help "$L/bin/$tool"

  L="$TMP/orphan-$tool"
  mkdir -p "$L/real" "$L/link"
  cp "$ENGINE/$tool" "$L/real/"
  ln -s "$L/real/$tool" "$L/link/$tool"
  out="$("$L/link/$tool" --help 2>&1)"
  rc=$?
  check "$tool missing lib fails loudly naming the target directory" bash -c '[ "$1" -ne 0 ] && case "$2" in *"/real/team-lib.sh"*) true ;; *) false ;; esac' _ "$rc" "$out"
  check "$tool missing lib fails loudly naming the link directory" bash -c 'case "$1" in *"/link/team-lib.sh"*) true ;; *) false ;; esac' _ "$out"
done

marked_lib() {
  cp "$ENGINE/team-lib.sh" "$1"
  cp "$ENGINE/team-authority.sh" "${1%/*}/team-authority.sh"
  printf 'echo "lib-marker:%s" >&2\n' "$2" >>"$1"
}

for tool in team-status team-schedule; do
  L="$TMP/winner-$tool"
  mkdir -p "$L/ov" "$L/bin"
  cp "$ENGINE/$tool" "$L/ov/"
  marked_lib "$L/ov/team-lib.sh" target
  marked_lib "$L/bin/team-lib.sh" beside
  ln -s "$L/ov/$tool" "$L/bin/$tool"
  out="$("$L/bin/$tool" --help 2>&1)"
  check "$tool sources the lib beside the link, not the one beside the target" bash -c 'case "$1" in *lib-marker:beside*) case "$1" in *lib-marker:target*) false ;; *) true ;; esac ;; *) false ;; esac' _ "$out"

  L="$TMP/chain-$tool"
  mkdir -p "$L/ov" "$L/inst" "$L/foreign"
  cp "$ENGINE/$tool" "$L/ov/"
  marked_lib "$L/inst/team-lib.sh" middle
  ln -s "$L/ov/$tool" "$L/inst/$tool"
  ln -s "$L/inst/$tool" "$L/foreign/$tool"
  out="$("$L/foreign/$tool" --help 2>&1)"
  check "$tool finds the lib at a middle hop of a foreign -> installed -> overlay chain" bash -c 'case "$1" in *lib-marker:middle*Usage:*) true ;; *) false ;; esac' _ "$out"

  L="$TMP/deadchain-$tool"
  mkdir -p "$L/ov" "$L/inst" "$L/foreign"
  cp "$ENGINE/$tool" "$L/ov/"
  ln -s "$L/ov/$tool" "$L/inst/$tool"
  ln -s "$L/inst/$tool" "$L/foreign/$tool"
  out="$("$L/foreign/$tool" --help 2>&1)"
  rc=$?
  check "$tool with no lib at any hop fails naming every hop" bash -c '[ "$1" -ne 0 ] && case "$2" in *"/foreign/team-lib.sh"*"/inst/team-lib.sh"*"/ov/team-lib.sh"*) true ;; *) false ;; esac' _ "$rc" "$out"
done

sources_lib() {
  local out
  out="$(bash -c '. "$1" && declare -F team_app_token >/dev/null && echo sourced' _ "$1" 2>&1)" || return 1
  case "$out" in *sourced*) ;; *) return 1 ;; esac
  [ -z "${2:-}" ] || case "$out" in *"$2"*) ;; *) return 1 ;; esac
}

L="$TMP/lib-overlay-lib"
mkdir -p "$L/inst" "$L/ov" "$L/engine"
cp "$ENGINE/team-lib.sh" "$ENGINE/team-authority.sh" "$L/engine/"
cp "$ENGINE/team-lib.sh" "$L/ov/team-lib.sh"
ln -s "$L/ov/team-lib.sh" "$L/inst/team-lib.sh"
ln -s "$L/engine/team-authority.sh" "$L/inst/team-authority.sh"
check "an overlay of only team-lib.sh finds team-authority.sh beside the link" sources_lib "$L/inst/team-lib.sh"

L="$TMP/lib-overlay-authority"
mkdir -p "$L/inst" "$L/ov" "$L/engine"
cp "$ENGINE/team-lib.sh" "$ENGINE/team-authority.sh" "$L/engine/"
cp "$ENGINE/team-authority.sh" "$L/ov/team-authority.sh"
printf 'echo "authority-marker:overlay"\n' >>"$L/ov/team-authority.sh"
ln -s "$L/engine/team-lib.sh" "$L/inst/team-lib.sh"
ln -s "$L/ov/team-authority.sh" "$L/inst/team-authority.sh"
check "an overlay of only team-authority.sh wins over the one beside the target" sources_lib "$L/inst/team-lib.sh" authority-marker:overlay

L="$TMP/lib-no-authority"
mkdir -p "$L/inst" "$L/ov"
cp "$ENGINE/team-lib.sh" "$L/ov/team-lib.sh"
ln -s "$L/ov/team-lib.sh" "$L/inst/team-lib.sh"
out="$(bash -c '. "$1"' _ "$L/inst/team-lib.sh" 2>&1)" && rc=0 || rc=$?
check "no team-authority.sh at any hop fails naming every place tried" bash -c '[ "$1" -ne 0 ] && case "$2" in *"/inst/team-authority.sh"*"/ov/team-authority.sh"*) true ;; *) false ;; esac' _ "$rc" "$out"

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
