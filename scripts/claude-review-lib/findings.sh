#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

findings_validate() {
  jq -r -f "$CR_LIB_DIR/findings-validate.jq" "$1"
}

findings_scope() {
  local dir
  dir=$(mktemp -d)
  printf '%s' "$2" > "$dir/ranges.json"
  printf '%s' "$1" | jq -c --slurpfile ranges "$dir/ranges.json" -f "$CR_LIB_DIR/findings-scope.jq"
  rm -rf "$dir"
}
