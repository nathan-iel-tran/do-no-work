#!/bin/bash
set -uo pipefail
IFS= read -r -d '' input
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
  guard_log autonomy-gate deps-missing ask "$input" ""
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"autonomy-gate: jq or python3 missing, prompting."}}'
  exit 0
fi
f="${HOME:-}/.claude/autonomy-level"
if [ "${#input}" -lt 20000 ] && { [ ! -e "$f" ] || [ -r "$f" ]; } \
   && [[ $input =~ \"command\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]]; then
  esc=${BASH_REMATCH[1]}
  pair=$'\x01' backslash='\' newline=$'\n' tab=$'\t' cr=$'\r' backspace=$'\b' formfeed=$'\f' quote='"'
  blank=" $tab$newline$cr$formfeed"$'\v'
  cmd=
  case $esc in
    *[[:cntrl:]]*) ;;
    *) cmd=${esc//"$backslash$backslash"/$pair} ;;
  esac
  case $cmd in
    ''|*"${backslash}u"*|*"$backslash/"*) ;;
    *)
      cmd=${cmd//"${backslash}n"/$newline}
      cmd=${cmd//"${backslash}t"/$tab}
      cmd=${cmd//"${backslash}r"/$cr}
      cmd=${cmd//"${backslash}b"/$backspace}
      cmd=${cmd//"${backslash}f"/$formfeed}
      cmd=${cmd//"$backslash$quote"/$quote}
      cmd=${cmd//"$pair"/$backslash}
      flat=${cmd//"$backslash$newline"/}
      flat=${flat//[\"\'\\]/}
      shopt -s nocasematch
      expansion="(^|[^A-Za-z0-9_-])(git|gh)[$blank][^;&|]*[\$\`{]"
      if [[ $cmd != *"\$'"* ]] \
         && ! [[ $flat =~ push|merge|api|graphql|update-ref|send-pack|commit|verify|hookspath|SKIP=|HUSKY=|GIT_CONFIG|alias|\.claude|claude/hooks|autonomy-level ]] \
         && ! [[ $flat =~ $expansion ]]; then
        exit 0
      fi
      shopt -u nocasematch ;;
  esac
fi
printf '%s' "$input" | python3 "$(dirname "$0")/autonomy_gate.py"
rc=$?
[ "$rc" -eq 0 ] && exit 0
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
guard_log autonomy-gate gate-failed deny "$input" ""
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"autonomy-gate: the gate failed unexpectedly, so the command is blocked."}}'
exit 0
