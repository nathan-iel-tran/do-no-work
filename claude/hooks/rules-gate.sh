#!/bin/bash
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RULES="$HERE/../rules.d"
[ -d "$RULES" ] || exit 0
if ! command -v python3 >/dev/null 2>&1; then
  echo '{"systemMessage":"rules-gate: python3 not found, rules.d is not enforced"}'
  exit 0
fi
exec python3 -S "$HERE/rules_gate.py" "$RULES"
