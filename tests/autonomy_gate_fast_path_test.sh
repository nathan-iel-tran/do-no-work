#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
count=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export CLAUDE_GUARD_LOG=/dev/null
export REAL_PUSH_GUARD="$REPO/claude/hooks/push-guard.py"
mkdir -p "$HOME/.claude" "$tmp/hooks" "$tmp/bin"
cp "$REPO/claude/hooks/autonomy-gate.sh" "$REPO/claude/hooks/autonomy_gate.py" \
   "$REPO/claude/hooks/guard-log.sh" "$REPO/claude/hooks/guard_log.py" "$tmp/hooks/"
printf '%s\n' \
  'import importlib.util, os' \
  'spec = importlib.util.spec_from_file_location("real_push_guard", os.environ["REAL_PUSH_GUARD"])' \
  'real = importlib.util.module_from_spec(spec)' \
  'spec.loader.exec_module(real)' \
  'strip_heredocs = real.strip_heredocs' \
  'def verdict(cmd, cwd, less):' \
  '    return "ASK\tparser reached"' > "$tmp/hooks/push-guard.py"
real_python=$(command -v python3)
printf '%s\n' '#!/bin/bash' ': > "$PYTHON_RAN"' "exec '$real_python' \"\$@\"" > "$tmp/bin/python3"
chmod +x "$tmp/bin/python3"
export PYTHON_RAN="$tmp/python-ran"
REACHED='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"autonomy-gate: parser reached"}}'

both() {
  local json=$1
  rm -f "$PYTHON_RAN"
  via_bash=$(printf '%s' "$json" | PATH="$tmp/bin:$PATH" bash "$tmp/hooks/autonomy-gate.sh" 2>&1)
  if [ -e "$PYTHON_RAN" ]; then delegated=yes; else delegated=no; fi
  via_python=$(printf '%s' "$json" | python3 "$tmp/hooks/autonomy_gate.py" 2>&1)
}
check() {
  local want=$1 name=$2 json=$3
  count=$((count + 1))
  both "$json"
  if [ "$via_bash" != "$via_python" ]; then
    echo "FAIL [$name] the two paths disagree: bash '$via_bash', python '$via_python': $json"; fail=1; return
  fi
  case $want in
    reached) [ "$via_bash" = "$REACHED" ] || { echo "FAIL [$name] did not reach the parser, got '$via_bash': $json"; fail=1; } ;;
    skipped) [ -z "$via_bash" ] && [ "$delegated" = no ] || { echo "FAIL [$name] want no decision and no python run, got '$via_bash', python ran: $delegated: $json"; fail=1; } ;;
    agree) ;;
  esac
}
command_json() { jq -nc --arg c "$1" '{tool_input:{command:$c},cwd:"/"}'; }
cmd() { check "$1" "$2" "$(command_json "$3")"; }

python_keywords=$(sed -n 's/^KEYWORDS = re.compile(r"\(.*\)"$/\1/p' "$REPO/claude/hooks/autonomy_gate.py" | tr '|' '\n')
[ -n "$python_keywords" ] || { echo "FAIL the KEYWORDS line of autonomy_gate.py was not found"; fail=1; }
parser_keywords="push merge api graphql update-ref send-pack commit verify hookspath SKIP= HUSKY= GIT_CONFIG alias"
bash_only_keywords=".claude claude/hooks autonomy-level"
for k in $python_keywords; do
  case " $parser_keywords " in *" $k "*) ;; *) echo "FAIL keyword '$k' of autonomy_gate.py is missing from this table"; fail=1 ;; esac
done

variants() {
  local k=$1 want=$2 i c head tail
  cmd "$want" "$k plain" "echo $k"
  cmd "$want" "$k upper" "echo $(printf '%s' "$k" | tr '[:lower:]' '[:upper:]')"
  cmd "$want" "$k after-newline" "true"$'\n'"$k"
  cmd "$want" "$k after-tab" "true;"$'\t'"$k"
  cmd "$want" "$k after-cr" "true;"$'\r'"$k"
  i=1
  while [ "$i" -lt "${#k}" ]; do
    head=${k:0:i}; tail=${k:i}; c=${tail:0:1}
    cmd "$want" "$k backslash-before-$c-at-$i" "echo $head\\$tail"
    case $c in
      [nNtTrR])
        cmd "$want" "$k double-quoted-backslash-$c-at-$i" "echo \"$head\\$tail\""
        cmd "$want" "$k backslash-pair-then-$c-at-$i" "echo $head\\\\$tail" ;;
    esac
    i=$((i + 1))
  done
  head=${k:0:1}; tail=${k:1}
  cmd "$want" "$k double-quote-split" "echo $head\"\"$tail"
  cmd "$want" "$k single-quote-split" "echo $head''$tail"
  cmd "$want" "$k continued-line" "echo $head\\"$'\n'"$tail"
}
for k in $parser_keywords; do variants "$k" reached; done
for k in $bash_only_keywords; do variants "$k" agree; done

cmd reached expansion-after-git 'git $x'
cmd reached expansion-after-git-tab $'git\t${a}sh origin'
cmd reached expansion-after-git-newline-first $'a=1\ngit `x`'
cmd reached expansion-after-gh 'gh pr {a,b}'
cmd reached expansion-after-git-form-feed $'git\f$x'
cmd reached expansion-after-git-vertical-tab $'git\v$x'
cmd reached ansi-c-quote "echo \$'x'"
cmd reached ansi-c-quote-keyword "git \$'pu\\x73h' origin"
check reached unicode-escape-keyword '{"tool_input":{"command":"gh pr merge 5"},"cwd":"/"}'
check reached solidus-escape '{"tool_input":{"command":"git push \/x"},"cwd":"/"}'
check agree solidus-escape-no-keyword '{"tool_input":{"command":"ls \/tmp"},"cwd":"/"}'
check agree empty-command '{"tool_input":{"command":""},"cwd":"/"}'
check agree kelvin-sign-is-not-k "$(printf '{"tool_input":{"command":"echo send-pac\342\204\252"},"cwd":"/"}')"
check reached key-order '{"cwd":"/","tool_input":{"description":"x","command":"git push"}}'
check reached spaced-key '{"tool_input":{"command" : "git push"},"cwd":"/"}'
check agree control-character-is-not-json "$(printf '{"tool_input":{"command":"echo me\001rge"},"cwd":"/"}')"
check agree nbsp-is-not-shell-space "$(printf '{"tool_input":{"command":"git\302\240$x"},"cwd":"/"}')"

cmd skipped ls 'ls -la'
cmd skipped git-status 'git status'
cmd skipped escapes-in-argument 'printf "a\nb\tc\rd"'
cmd skipped backslash-pairs 'echo a\\nb \\t \\r'
cmd skipped real-newline-and-tab $'echo a\n\techo b'
cmd skipped dollar-outside-git 'echo $HOME && ls {a,b}'
cmd skipped backspace-and-form-feed $'echo a\bb\fc'

if [ "$fail" -eq 0 ]; then echo "ok   autonomy_gate_fast_path: $count commands, the bash and python fast paths agree"; else echo "autonomy_gate_fast_path: FAIL"; fi
exit "$fail"
