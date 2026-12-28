#!/bin/bash
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: scripts/claude-review-jq-compile.sh [libdir]
Compiles every *.jq file in libdir (default scripts/claude-review-lib) and exits 1 when any fails to compile.
Variables a file reads ($name) are passed as null, so only compile errors (jq exit 3) and unreadable files (exit 2) count; files that only
define functions are checked through an include. JQ=<binary> picks the jq to test (default jq).
JQ_EXPECT_VERSION=<jq-1.7.1> fails unless the binary reports exactly that version.
USAGE
}

case "${1:-}" in -h|--help) usage; exit 0 ;; esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lib="${1:-$here/claude-review-lib}"
jq_bin="${JQ:-jq}"

if ! version="$("$jq_bin" --version 2>&1)"; then
  echo "claude-review-jq-compile: cannot run $jq_bin" >&2
  exit 1
fi
if [ -n "${JQ_EXPECT_VERSION:-}" ] && [ "$version" != "$JQ_EXPECT_VERSION" ]; then
  echo "claude-review-jq-compile: expected $JQ_EXPECT_VERSION, $jq_bin is $version" >&2
  exit 1
fi

shopt -s nullglob
files=("$lib"/*.jq)
if [ "${#files[@]}" -eq 0 ]; then
  echo "claude-review-jq-compile: no .jq files in $lib" >&2
  exit 1
fi

variables() {
  grep -o '\$[A-Za-z_][A-Za-z0-9_]*' "$1" | sort -u | sed 's/^\$//' | grep -v -x -e ENV -e __loc__ || true
}

compile() {
  local file="$1" name args=() v err rc
  name="$(basename "$file" .jq)"
  while IFS= read -r v; do
    [ -n "$v" ] && args+=(--argjson "$v" null)
  done < <(variables "$file")
  err="$(echo null | "$jq_bin" -L "$lib" ${args[@]+"${args[@]}"} -f "$file" 2>&1 >/dev/null)"
  rc=$?
  if [ "$rc" -eq 3 ] && [[ "$err" == *"Top-level program not given"* ]]; then
    err="$("$jq_bin" -n -L "$lib" "include \"$name\"; ." 2>&1 >/dev/null)"
    rc=$?
  fi
  if [ "$rc" -eq 2 ] || [ "$rc" -eq 3 ]; then
    printf 'FAIL %s\n%s\n' "$(basename "$file")" "$err"
    return 1
  fi
  printf 'ok   %s\n' "$(basename "$file")"
}

failed=0
for f in "${files[@]}"; do
  compile "$f" || failed=$((failed + 1))
done

echo "$version"
if [ "$failed" -gt 0 ]; then
  echo "$failed file(s) failed to compile"
  exit 1
fi
echo "all ${#files[@]} files compile"
