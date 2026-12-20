#!/bin/bash
set -uo pipefail

ROOT="${1:?usage: stop-typecheck.sh <repo-root> <edited-files-list>}"
LIST="${2:?edited files list}"
TAB=$'\t'
FOUND=0
BASE_STATE=""
NOTED=""
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
trap 'exit 143' TERM INT
cd "$ROOT" || exit 0

note() { echo "stop-typecheck: $*" >&2; }

note_once() {
  case " $NOTED " in *" $1 "*) return 0 ;; esac
  NOTED="$NOTED $1"
  note "$2"
}

edited_matching() {
  local f
  while IFS= read -r f; do
    case "$f" in "$ROOT"/*) ;; *) continue ;; esac
    [ -f "$f" ] || continue
    "$1" "$f" && printf '%s\n' "$f"
  done < "$LIST" | sort -u
}

is_ts() { case "$1" in *.ts | *.tsx | *.mts | *.cts) return 0 ;; esac; return 1; }
is_py() { case "$1" in *.py) return 0 ;; esac; return 1; }

has_ruff_config() {
  [ -f "$1/ruff.toml" ] || [ -f "$1/.ruff.toml" ] && return 0
  [ -f "$1/pyproject.toml" ] && grep -q '^\[tool\.ruff' "$1/pyproject.toml"
}

config_dir() {
  local dir
  dir=$(dirname "$1")
  while :; do
    "$2" "$dir" && { printf '%s' "$dir"; return 0; }
    [ "$dir" = "$ROOT" ] && return 1
    dir=$(dirname "$dir")
    case "$dir" in "$ROOT" | "$ROOT"/*) ;; *) return 1 ;; esac
  done
}

under_dir() {
  awk -v d="$1/" 'index($0, d) == 1 { print substr($0, length(d) + 1) }' "$2"
}

has_tsconfig() { [ -f "$1/tsconfig.json" ]; }

find_bin() {
  local dir="$1"
  while :; do
    [ -x "$dir/node_modules/.bin/tsc" ] && { printf '%s' "$dir/node_modules/.bin/tsc"; return 0; }
    [ "$dir" = "$ROOT" ] && return 1
    dir=$(dirname "$dir")
  done
}

key_tsc() {
  awk -v T="$TAB" '
    /^[[:space:]]*$/ || /^[[:space:]]/ { next }
    match($0, /^[^(]*\([0-9]+,[0-9]+\): /) {
      path = $0; sub(/\([0-9]+,[0-9]+\): .*/, "", path)
      print path T substr($0, RLENGTH + 1) T $0; next
    }
    { print "" T $0 T $0 }'
}

key_ruff() {
  awk -v T="$TAB" '
    match($0, /^[^:]+:[0-9]+:[0-9]+: /) {
      path = $0; sub(/:[0-9]+:[0-9]+: .*/, "", path)
      print path T substr($0, RLENGTH + 1) T $0
    }'
}

only_wanted() {
  awk -F"$TAB" -v list="$1" '
    BEGIN { while ((getline line < list) > 0) w[line] = 1 }
    $1 == "" || ($1 in w)'
}

new_only() {
  awk -F"$TAB" -v base="$1" '
    BEGIN { while ((getline line < base) > 0) { split(line, p, FS); seen[p[1] FS p[2]] = 1 } }
    !(($1 FS $2) in seen) { print $3 }' "$2"
}

ensure_base() {
  [ -n "$BASE_STATE" ] && return 0
  mkdir "$WORK/base"
  if git -C "$ROOT" archive -o "$WORK/base.tar" HEAD 2>/dev/null && tar -xf "$WORK/base.tar" -C "$WORK/base" 2>/dev/null; then
    BASE_STATE=ok
  else
    BASE_STATE=none
    note "no HEAD to compare against; every finding in edited files counts"
  fi
}

link_modules() {
  local d="$1"
  while :; do
    if [ -d "$ROOT/$d/node_modules" ] && [ -d "$WORK/base/$d" ] && [ ! -e "$WORK/base/$d/node_modules" ]; then
      ln -s "$ROOT/$d/node_modules" "$WORK/base/$d/node_modules"
    fi
    [ "$d" = . ] && break
    d=$(dirname "$d")
  done
}

report() {
  FOUND=1
  printf '%s\n' "$1"
  printf '%s\n' "$2"
}

tsc_run() {
  local dir="$1" tsc="$2" info="$3" out="$4" raw rc=0
  raw=$(cd "$dir" && "$tsc" --noEmit --incremental --tsBuildInfoFile "$info" -p . --pretty false 2>&1) || rc=$?
  if [ "$rc" -gt 2 ] || { [ "$rc" -ne 0 ] && ! grep -q 'error TS[0-9]' <<<"$raw"; }; then
    TSC_CRASH="exit $rc: $(awk 'NR == 1' <<<"$raw")"
    : > "$out"
    return 1
  fi
  printf '%s\n' "$raw" | key_tsc > "$out"
}

check_tsc_dir() {
  local dir="$1" tsc rel wanted="$WORK/want" cur="$WORK/cur" base="$WORK/basekeys" all="$WORK/allkeys" fresh
  tsc=$(find_bin "$dir") || { note_once tsc "no node_modules/.bin/tsc above $dir; skipping type check"; return 0; }
  rel=${dir#"$ROOT"}
  rel=${rel#/}
  : "${rel:=.}"
  under_dir "$dir" "$WORK/ts-files" > "$wanted"
  tsc_run "$dir" "$tsc" "$WORK/cur.tsbuildinfo" "$all" || { note "tsc crashed in $rel ($TSC_CRASH); skipping type check"; return 0; }
  only_wanted "$wanted" < "$all" > "$cur"
  [ -s "$cur" ] || return 0
  : > "$base"
  ensure_base
  if [ "$BASE_STATE" = ok ] && [ -d "$WORK/base/$rel" ]; then
    link_modules "$rel"
    tsc_run "$WORK/base/$rel" "$tsc" "$WORK/base.tsbuildinfo" "$base" || note "tsc crashed on HEAD in $rel ($TSC_CRASH); every finding counts"
  fi
  fresh=$(new_only "$base" "$cur")
  [ -n "$fresh" ] && report "tsc --noEmit -p $rel: new errors" "$fresh"
  return 0
}

check_ts() {
  local f dir
  edited_matching is_ts > "$WORK/ts-files"
  [ -s "$WORK/ts-files" ] || return 0
  while IFS= read -r f; do
    dir=$(config_dir "$f" has_tsconfig) && printf '%s\n' "$dir"
  done < "$WORK/ts-files" | sort -u > "$WORK/ts-dirs"
  while IFS= read -r dir; do
    check_tsc_dir "$dir"
  done < "$WORK/ts-dirs"
}

ruff_keyed() {
  local dir="$1" out rc=0
  shift
  out=$(cd "$dir" && ruff check --no-cache --output-format concise -- "$@" 2>&1) || rc=$?
  if [ "$rc" -gt 1 ]; then
    printf '%s\n' "$out" | awk -v T="$TAB" '{ print "" T $0 T $0 }'
    return 0
  fi
  printf '%s\n' "$out" | key_ruff
}

check_ruff_dir() {
  local dir="$1" rel f files=() cur="$WORK/rcur" base="$WORK/rbase" fresh
  rel=${dir#"$ROOT"}
  rel=${rel#/}
  : "${rel:=.}"
  while IFS= read -r f; do
    files+=("$f")
  done < <(under_dir "$dir" "$WORK/py-files")
  ruff_keyed "$dir" "${files[@]}" > "$cur"
  [ -s "$cur" ] || return 0
  : > "$base"
  ensure_base
  [ "$BASE_STATE" = ok ] && [ -d "$WORK/base/$rel" ] && ruff_keyed "$WORK/base/$rel" "${files[@]}" > "$base"
  fresh=$(new_only "$base" "$cur")
  [ -n "$fresh" ] && report "ruff check ($rel): new findings" "$fresh"
  return 0
}

check_py() {
  local f dir
  edited_matching is_py > "$WORK/py-all"
  [ -s "$WORK/py-all" ] || return 0
  : > "$WORK/py-files"
  : > "$WORK/py-dirs"
  while IFS= read -r f; do
    dir=$(config_dir "$f" has_ruff_config) || continue
    printf '%s\n' "$f" >> "$WORK/py-files"
    printf '%s\n' "$dir" >> "$WORK/py-dirs"
  done < "$WORK/py-all"
  [ -s "$WORK/py-dirs" ] || return 0
  command -v ruff >/dev/null 2>&1 || { note "ruff not on PATH; skipping lint check"; return 0; }
  while IFS= read -r dir; do
    check_ruff_dir "$dir"
  done < <(sort -u "$WORK/py-dirs")
}

check_ts
check_py
[ "$FOUND" = 0 ]
