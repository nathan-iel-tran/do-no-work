#!/bin/bash
set -uo pipefail
umask 077

INPUT=$(cat)
{ read -r SESSION; read -r CWD; read -r FILE; } < <(
  printf '%s' "$INPUT" | jq -r '(.session_id // "none"), (.cwd // ""), (.tool_input.file_path // "")' 2>/dev/null
)
[ -n "${FILE:-}" ] || exit 0

SESSION=$(printf '%s\n' "$SESSION" | tr -c 'A-Za-z0-9_-' '_')
ACC_DIR="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}/claude-$(id -u)}"
[ -d "$ACC_DIR" ] || mkdir -m 700 "$ACC_DIR" 2>/dev/null
[ -d "$ACC_DIR" ] && [ ! -L "$ACC_DIR" ] && [ -O "$ACC_DIR" ] || exit 0
ACC="$ACC_DIR/claude-edited-$SESSION"
[ -L "$ACC" ] && exit 0

case "$FILE" in
  /*) ;;
  *) FILE="${CWD:-.}/$FILE" ;;
esac
REST=$(basename "$FILE")
DIR=$(dirname "$FILE")
while [ ! -d "$DIR" ] && [ "$DIR" != / ]; do
  REST="$(basename "$DIR")/$REST"
  DIR=$(dirname "$DIR")
done
DIR=$(cd "$DIR" 2>/dev/null && pwd -P) || exit 0
FILE="${DIR%/}/$REST"

grep -qxF -- "$FILE" "$ACC" 2>/dev/null || printf '%s\n' "$FILE" >> "$ACC"
exit 0
