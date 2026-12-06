#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

exec_log_analyze() {
  local f="$1" ws="$2" out
  if [ ! -s "$f" ]; then
    echo '{"state":"missing","reads":[],"greps":[],"shown":{},"headers":[]}'
    return 0
  fi
  if out=$(jq -c -L "$CR_LIB_DIR" --arg ws "$ws" -f "$CR_LIB_DIR/exec-log.jq" "$f" 2> /dev/null); then
    printf '%s\n' "$out"
    return 0
  fi
  echo '{"state":"unparseable","reads":[],"greps":[],"shown":{},"headers":[]}'
}
