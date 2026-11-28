#!/bin/bash
# Autonomy dial enforcement + tamper guard. Runs on EVERY Bash call. Fork-free fast exit when the
# command text cannot trigger any check; otherwise one python process (autonomy_gate.py) decides.
set -uo pipefail
IFS= read -r -d '' input
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"autonomy-gate: jq or python3 missing, prompting."}}'
  exit 0
fi
# Necessary conditions for any non-silent verdict, checked on the JSON-escaped command text (a superset of
# the decoded, heredoc-stripped text): push-guard keywords, ANSI-C quoting, a path naming the dial or hooks,
# JSON escapes that could hide any of those, and backslash-newline continuations, which the tokenizer joins.
# False positives only cost a python run.
f="${HOME:-}/.claude/autonomy-level"
if [ "${#input}" -lt 20000 ] && { [ ! -e "$f" ] || [ -r "$f" ]; } \
   && [[ $input =~ \"command\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]]; then
  esc=${BASH_REMATCH[1]}
  flat=${esc//'\\\n'/}
  flat=${flat//[\"\'\\]/}
  shopt -s nocasematch
  case $esc in
    *'\u'*|*'\/'*|*"\$'"*) ;;
    *)
      if ! [[ $flat =~ push|merge|api|graphql|update-ref|commit|verify|hookspath|SKIP=|HUSKY=|GIT_CONFIG|alias|claude|autonomy-level ]]; then
        exit 0
      fi ;;
  esac
  shopt -u nocasematch
fi
exec python3 "$(dirname "$0")/autonomy_gate.py" <<<"$input"
