#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
now_ms() { python3 -c 'import time; print(int(time.time() * 1000))'; }

mkenv() {
  local d="$tmp/$1"
  mkdir -p "$d/hooks" "$d/rules.d"
  cp "$REPO/claude/hooks/rules-gate.sh" "$REPO/claude/hooks/rules_gate.py" "$d/hooks/"
  echo "$d"
}

run() {
  local env="$1" json="$2"
  printf '%s' "$json" | bash "$env/hooks/rules-gate.sh" 2>"$env/stderr"
}
bash_json() { jq -nc --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}'; }
edit_json() { jq -nc --arg p "$1" --arg c "$2" '{tool_name:"Write",tool_input:{file_path:$p,content:$c}}'; }

verdict() {
  local out
  out="$(run "$1" "$2" || true)"
  if [ -z "$out" ]; then echo none; return; fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // (if .hookSpecificOutput.additionalContext then "warn" else "diag" end)'
}

expect() {
  local name="$1" env="$2" want="$3" json="$4" got
  got="$(verdict "$env" "$json")"
  if [ "$got" = "$want" ]; then echo "ok   $name -> $want"; else echo "FAIL $name -> $got (want $want)"; fail=1; fi
}

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi
}

seed=$(mkenv seed)
cp "$REPO"/claude/rules.d/*.md "$seed/rules.d/"

echo "-- seed rules: real past instances"
expect "pass piped into gh secret set" "$seed" deny "$(bash_json 'pass personal/discord-bot-token | gh secret set DISCORD_BOT_TOKEN')"
expect "pass after &&" "$seed" deny "$(bash_json 'cd x && pass show personal/cloudflare-token')"
expect "pass in command substitution" "$seed" deny "$(bash_json "T=\$(pass personal/soil-staging-auth)")"
expect "pass word in a commit message" "$seed" none "$(bash_json 'git commit -m "pass personal/x docs"')"
expect "passwd is not pass" "$seed" none "$(bash_json 'passwd personal/x')"
expect "git stash then pop" "$seed" warn "$(bash_json 'git stash && git checkout main && git stash pop')"
expect "bare git stash" "$seed" warn "$(bash_json 'git stash')"
expect "git -C stash push" "$seed" warn "$(bash_json 'git -C ~/Github/app stash push -m x')"
expect "git stash list is fine" "$seed" none "$(bash_json 'git stash list')"
expect "git status is fine" "$seed" none "$(bash_json 'git status')"
expect "sed -i without suffix" "$seed" warn "$(bash_json "sed -i \"s#bash '~/.claude/hooks/a.sh' session#bash ~/.claude/hooks/a.sh session#\" claude/settings.example.json")"
expect "sed -i with .bak suffix" "$seed" none "$(bash_json "sed -i.bak 's/a/b/' f")"
expect "sed -i with empty BSD suffix" "$seed" none "$(bash_json "sed -i '' 's/a/b/' f")"
expect "sed without -i" "$seed" none "$(bash_json "sed 's/a/b/' f")"
expect "Edit tool call is ignored by bash rules" "$seed" none "$(edit_json /x/a.sh 'pass personal/x')"
check "deny message points at the ! prefix" "run '$seed' '$(bash_json 'pass personal/x')' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -q 'via the .!. prefix'"
check "warn carries no permission decision" "[ \"\$(run '$seed' '$(bash_json 'git stash')' | jq -r '.hookSpecificOutput.permissionDecision // \"unset\"')\" = unset ]"
check "warn also sets systemMessage" "run '$seed' '$(bash_json 'git stash')' | jq -e '.systemMessage | contains(\"WIP commit\")' >/dev/null"

echo "-- rule semantics"
e=$(mkenv sem)
cat > "$e/rules.d/a-file.md" <<'R'
---
name: no-todo-in-sh
event: file
path: *.sh
pattern: TODO\(
action: block
message: no TODO in scripts
---
R
cat > "$e/rules.d/b-off.md" <<'R'
---
name: off
enabled: false
event: bash
pattern: echo
action: block
message: should never fire
---
R
cat > "$e/rules.d/c-body.md" <<'R'
---
name: body-message
event: bash
pattern: curl\s+http://
---
Use https.
R
expect "file rule matches path and content" "$e" deny "$(edit_json /r/a.sh 'x TODO(me)')"
expect "file rule skips other paths" "$e" none "$(edit_json /r/a.md 'x TODO(me)')"
expect "file rule skips other content" "$e" none "$(edit_json /r/a.sh 'clean')"
expect "disabled rule never fires" "$e" none "$(bash_json 'echo hi')"
expect "body is the message and action defaults to warn" "$e" warn "$(bash_json 'curl http://x')"
check "body text reaches the warning" "run '$e' '$(bash_json 'curl http://x')' | jq -r .hookSpecificOutput.additionalContext | grep -q 'Use https'"
multi=$(jq -nc '{tool_name:"MultiEdit",tool_input:{file_path:"/r/a.sh",edits:[{old_string:"a",new_string:"ok"},{old_string:"b",new_string:"TODO(x)"}]}}')
expect "MultiEdit new_string is scanned" "$e" deny "$multi"
cat > "$e/rules.d/d-also.md" <<'R'
---
name: also
event: bash
pattern: curl
action: warn
message: second
---
R
check "messages from several rules are all listed, in file order" "run '$e' '$(bash_json 'curl http://x')' | jq -r .hookSpecificOutput.additionalContext | tr '\n' ' ' | grep -Eq 'body-message.*also'"
cat > "$e/rules.d/0-block.md" <<'R'
---
name: first-block
event: bash
pattern: curl
action: block
message: stop
---
R
expect "block wins over warn" "$e" deny "$(bash_json 'curl http://x')"

echo "-- protections"
p=$(mkenv prot)
cat > "$p/rules.d/1-badregex.md" <<'R'
---
name: bad-regex
event: bash
pattern: (unclosed
action: block
message: x
---
R
cat > "$p/rules.d/2-noevent.md" <<'R'
---
name: no-event
pattern: x
action: block
message: x
---
R
cat > "$p/rules.d/3-stop.md" <<'R'
---
name: stop-rule
event: stop
pattern: x
action: block
message: x
---
R
printf 'no frontmatter at all\n' > "$p/rules.d/4-plain.md"
{ printf -- '---\nname: big\nevent: bash\npattern: x\naction: block\nmessage: x\n---\n'; head -c 70000 /dev/zero | tr '\0' 'a'; } > "$p/rules.d/5-big.md"
printf -- '---\nname: longpat\nevent: bash\npattern: %s\naction: block\nmessage: x\n---\n' "$(head -c 600 /dev/zero | tr '\0' 'a')" > "$p/rules.d/6-longpat.md"
cat > "$p/rules.d/7-good.md" <<'R'
---
name: good
event: bash
pattern: forbidden
action: block
message: good rule fired
---
R
expect "valid rule still blocks beside broken ones" "$p" deny "$(bash_json 'run forbidden')"
for f in 1-badregex 2-noevent 3-stop 4-plain 5-big 6-longpat; do
  check "stderr names $f.md" "grep -q '$f.md' '$p/stderr'"
done
check "each broken rule warns once" "[ \"\$(grep -c 'rules-gate: skipped' '$p/stderr')\" = 6 ]"
check "systemMessage tells the user a rule was skipped" "run '$p' '$(bash_json 'echo ok')' | jq -e '.systemMessage | contains(\"skipped\")' >/dev/null"
check "broken rules never make the hook exit non-zero" "printf '%s' '$(bash_json 'x')' | bash '$p/hooks/rules-gate.sh' >/dev/null 2>&1"

c=$(mkenv cat)
cat > "$c/rules.d/1-evil.md" <<'R'
---
name: evil
event: bash
pattern: (a+)+$
action: block
message: should time out
---
R
long="$(head -c 40 /dev/zero | tr '\0' a)b"
start=$(now_ms)
got="$(verdict "$c" "$(bash_json "$long")")"
ms=$(( $(now_ms) - start ))
if [ "$got" != deny ] && [ "$ms" -lt 1000 ]; then echo "ok   catastrophic regex abandoned in ${ms}ms, not blocked ($got)"; else echo "FAIL catastrophic regex -> $got in ${ms}ms"; fail=1; fi
check "timeout is reported on stderr" "grep -q 'timed out' '$c/stderr'"

echo "-- absent rules"
n=$(mkenv none)
rmdir "$n/rules.d"
expect "no rules.d is no opinion" "$n" none "$(bash_json 'pass personal/x')"
check "no rules.d is silent" "[ ! -s '$n/stderr' ]"
expect "empty rules.d is no opinion" "$(mkenv empty)" none "$(bash_json 'git stash')"
expect "malformed hook input is no opinion" "$seed" none 'not json'

echo "-- hardening: crashes"
h=$(mkenv hard)
cat > "$h/rules.d/0-overflow.md" <<'R'
---
name: overflow
event: bash
pattern: a{99999999999}
action: block
message: x
---
R
deep=$(python3 -c 'print("(" * 5000 + "a" + ")" * 5000)')
printf -- '---\nname: deep\nevent: bash\npattern: %s\naction: block\nmessage: x\n---\n' "$deep" > "$h/rules.d/1-deep.md"
mkfifo "$h/rules.d/2-fifo.md"
printf -- '---\nname: scalar\nevent: bash\npattern: x\naction: block\nmessage: |\n  multi\n---\n' > "$h/rules.d/3-scalar.md"
cat > "$h/rules.d/9-good.md" <<'R'
---
name: good
event: bash
pattern: forbidden
action: block
message: good rule fired
---
R
code=0
bounded() { python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:], stdin=sys.stdin, timeout=10).returncode)' "$@"; }
printf '%s' "$(bash_json 'run forbidden')" | bounded bash "$h/hooks/rules-gate.sh" >"$h/out" 2>"$h/stderr" || code=$?
check "overflow, deep-nesting, FIFO and block-scalar rules do not crash or hang the hook" "[ $code = 0 ]"
check "valid block rule still denies" "jq -e '.hookSpecificOutput.permissionDecision == \"deny\"' '$h/out' >/dev/null"
for f in 0-overflow 1-deep 2-fifo 3-scalar; do check "stderr names $f.md" "grep -q '$f.md' '$h/stderr'"; done
check "block scalar is named in its skip reason" "grep -q 'block scalars unsupported' '$h/stderr'"

echo "-- hardening: malformed payloads"
for payload in \
  '{"tool_name":"Bash","tool_input":"oops"}' \
  '{"tool_name":"Bash","tool_input":{"command":["a"]}}' \
  '{"tool_name":"MultiEdit","tool_input":{"file_path":"/a.sh","edits":["x",3,{"new_string":"ok"}]}}' \
  '{"tool_name":"MultiEdit","tool_input":{"file_path":"/a.sh","edits":"x"}}' \
  '{"tool_name":"Write","tool_input":{"file_path":7,"content":"x"}}' \
  '[1,2]'; do
  code=0
  printf '%s' "$payload" | bash "$seed/hooks/rules-gate.sh" >/dev/null 2>"$seed/stderr" || code=$?
  check "payload $payload exits 0" "[ $code = 0 ]"
  check "payload $payload leaves no traceback" "! grep -q Traceback '$seed/stderr'"
done
printf '%s' '{"tool_name":"Bash","tool_input":{"command":[1]}}' | bash "$seed/hooks/rules-gate.sh" >"$seed/out" 2>"$seed/stderr" || true
check "non-string command is reported" "grep -q 'not a string' '$seed/stderr'"
good_edit='{"tool_name":"MultiEdit","tool_input":{"file_path":"/r/a.sh","edits":["x",{"new_string":"TODO(x)"}]}}'
expect "bad edits entry does not hide a good one" "$e" deny "$good_edit"

echo "-- hardening: multi-line and wrapped commands"
expect "pass after a newline" "$seed" deny "$(bash_json $'cd x\npass show personal/x')"
expect "pass after sudo" "$seed" deny "$(bash_json 'sudo pass show personal/x')"
expect "pass after env VAR=x" "$seed" deny "$(bash_json 'env GNUPGHOME=/x pass show personal/x')"
expect "pass after timeout N" "$seed" deny "$(bash_json 'timeout 5 pass personal/x')"
expect "pass after then" "$seed" deny "$(bash_json $'if true; then pass personal/x; fi')"
expect "pass after do" "$seed" deny "$(bash_json 'for i in 1; do pass personal/x; done')"
expect "pass in a backtick" "$seed" deny "$(bash_json $'T=\x60pass personal/x\x60')"
expect "echo pass is not pass" "$seed" none "$(bash_json 'echo pass personal/x')"
expect "git stash after a newline" "$seed" warn "$(bash_json $'git add -A\ngit stash')"
expect "sed -i after a newline" "$seed" warn "$(bash_json $'cd x\nsed -i s/a/b/ f')"
expect "commit message mentioning git stash" "$seed" none "$(bash_json 'git commit -m "avoid git stash here"')"
expect "commit message mentioning pass" "$seed" none "$(bash_json 'git commit -m "docs: pass personal/x"')"

echo "-- quoted and heredoc text"
heredoc_log=$'python3 - <<\'EOF\'\nopen("log.md","a").write("- rules-gate denied multi-line `pass show | gh secret set` earlier\\n")\nEOF'
expect "backtick pass inside a quoted heredoc" "$seed" none "$(bash_json "$heredoc_log")"
expect "backtick pass inside an unquoted heredoc still expands" "$seed" deny "$(bash_json $'cat <<EOF\nnote `pass show personal/x`\nEOF')"
expect "dollar-paren pass inside an unquoted heredoc" "$seed" deny "$(bash_json $'cat <<EOF\n$(pass show personal/x)\nEOF')"
expect "backtick pass inside an indented quoted heredoc" "$seed" none "$(bash_json $'cat <<-\'EOF\'\n\tnote `pass show x`\n\tEOF')"
expect "pass after a here-string" "$seed" deny "$(bash_json $'cat <<< x\npass show personal/x | gh secret set X')"
expect "pass after shell arithmetic shift" "$seed" deny "$(bash_json $'echo $((1<<N))\npass show personal/x')"
expect "pass after a quoted heredoc operator" "$seed" deny "$(bash_json $'echo "<<\'EOF\'"\npass show personal/x')"
expect "pass after an unterminated heredoc" "$seed" deny "$(bash_json $'cat <<\'EOF\'\npass show personal/x')"
expect "backtick pass inside a commit message" "$seed" none "$(bash_json $'git commit -m "fix \x60pass show x\x60 handling"')"
expect "backtick pass inside single quotes" "$seed" none "$(bash_json "echo 'see \`pass show x\`'")"
expect "pass after a closed heredoc" "$seed" deny "$(bash_json $'cat <<EOF\nhi\nEOF\npass show personal/x')"
expect "pass after a quoted string" "$seed" deny "$(bash_json $'echo "a `b`"; pass show personal/x')"
expect "pass piped into gh secret set" "$seed" deny "$(bash_json 'pass personal/x | gh secret set X')"
expect "echo of a backtick pass" "$seed" deny "$(bash_json $'echo \x60pass show personal/x\x60')"
expect "dollar-paren pass" "$seed" deny "$(bash_json $'\x24(pass show personal/x)')"
expect "pass inside a quote opened on an earlier line" "$seed" deny "$(bash_json $'echo "<<\'EOF\'\n"; pass show personal/x | gh secret set X\nEOF')"
expect "pass after a heredoc operator in a comment" "$seed" deny "$(bash_json $'true # <<\'EOF\'\npass show personal/x\nEOF')"
expect "pass in a bash heredoc is a real command" "$seed" deny "$(bash_json $'bash <<\'EOF\'\npass show personal/x\nEOF')"
expect "pass in a piped sh heredoc is a real command" "$seed" deny "$(bash_json $'cat x | sh <<\'EOF\'\npass show personal/x\nEOF')"
expect "pass in an eval heredoc is a real command" "$seed" deny "$(bash_json $'eval "$(cat)" <<\'EOF\'\npass show personal/x\nEOF')"

echo "-- normalisation stays linear"
timed_none() {
  local name="$1" payload="$2" ms
  start=$(now_ms)
  verdict "$seed" "$payload" > /dev/null
  ms=$(( $(now_ms) - start ))
  check "$name (${ms}ms)" "[ $ms -lt 1000 ]"
}
timed_none "100k open parens on one line" "$(python3 -c 'import json; print(json.dumps({"tool_name":"Bash","tool_input":{"command":"(" * 100000}}))')"
timed_none "40k unterminated heredoc lines" "$(python3 -c 'import json; print(json.dumps({"tool_name":"Bash","tool_input":{"command":"cat <<\x27A\x27\n" * 40000}}))')"

echo "-- hardening: stash forms"
for c in 'git stash -u' 'git stash --include-untracked' 'git stash -m x' 'git stash drop' 'git stash -- file' 'git --no-pager stash' 'git -c k=v stash' 'git stash push -m x' 'git stash apply' 'git stash clear'; do
  expect "$c" "$seed" warn "$(bash_json "$c")"
done
for c in 'git stash list' 'git stash show -p' 'git stash branch b' 'git stash list --oneline'; do
  expect "$c" "$seed" none "$(bash_json "$c")"
done

echo "-- hardening: sed forms"
for c in "sed -e 's/a/b/' -i f" "sed -n -e p -i f" "sed --in-place s/a/b/ f" "sed -ni p f" "sed -E -e 's/a b/c/' -i f"; do
  expect "$c" "$seed" warn "$(bash_json "$c")"
done
for c in "sed -i.bak 's/a/b/' f" "sed -i '' s/a/b/ f" "sed --in-place=.bak s/a/b/ f" "sed -n -e p f" "sed -e 's/a/b/' -i.bak f"; do
  expect "$c" "$seed" none "$(bash_json "$c")"
done

echo "-- hardening: truncation"
t=$(mkenv trunc)
cat > "$t/rules.d/1-block.md" <<'R'
---
name: tail-block
event: file
pattern: BADWORD
action: block
message: no badword
---
R
huge_json() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Write","tool_input":{"file_path":"/r/a.sh","content":sys.argv[1].replace("PAD"," " * 300000)}}))' "$1"; }
expect "block word at the head of a huge file" "$t" deny "$(huge_json BADWORDPAD)"
expect "block word at the tail of a huge file" "$t" deny "$(huge_json PADBADWORD)"
run "$t" "$(huge_json PADclean)" >"$t/out" || true
check "truncation is reported" "grep -q 'truncated' '$t/stderr' && jq -e '.systemMessage | contains(\"truncated\")' '$t/out' >/dev/null"

echo "-- hardening: platforms without setitimer"
harness() {
  python3 -S -c '
import signal, sys
del signal.setitimer
sys.path.insert(0, sys.argv[1])
import rules_gate
rules_gate.HAS_TIMER = False
sys.argv = ["x", sys.argv[2]]
sys.exit(rules_gate.main())' "$1/hooks" "$1/rules.d"
}
code=0
bash_json 'run forbidden' | harness "$p" >"$p/out" 2>"$p/stderr" || code=$?
check "no setitimer: exits 0 and still denies" "[ $code = 0 ] && jq -e '.hookSpecificOutput.permissionDecision == \"deny\"' '$p/out' >/dev/null"
check "no setitimer: reports the missing per-regex timeout" "grep -q 'per-regex timeout unavailable' '$p/stderr'"

echo "-- hardening: encodings"
x=$(mkenv enc)
printf '\xef\xbb\xbf---\r\nname: bom-crlf\r\nevent: bash\r\npattern: forbidden\r\naction: block\r\nmessage: bom crlf rule fired\r\n---\r\n' > "$x/rules.d/1-bom.md"
printf -- '---\r\nname: crlf\r\nevent: bash\r\npattern: banned\r\naction: block\r\nmessage: crlf rule fired\r\n---\r\n' > "$x/rules.d/2-crlf.md"
expect "BOM and CRLF rule loads" "$x" deny "$(bash_json 'run forbidden')"
expect "CRLF rule loads" "$x" deny "$(bash_json 'run banned')"
check "CRLF does not leak into the message" "run '$x' '$(bash_json 'run banned')' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -qv $'\\r'"
check "BOM and CRLF rules load without a skip warning" "[ ! -s '$x/stderr' ]"

echo "-- hardening: limits"
l=$(mkenv cap)
for i in $(seq 100); do
  printf -- '---\nname: r%s\nevent: bash\npattern: neverhere%s\naction: warn\nmessage: x\n---\n' "$i" "$i" > "$l/rules.d/$(printf 'r%03d' "$i").md"
done
printf -- '---\nname: late\nevent: bash\npattern: forbidden\naction: block\nmessage: late\n---\n' > "$l/rules.d/z-late.md"
expect "rule past the 100-rule cap is not loaded" "$l" diag "$(bash_json 'run forbidden')"
check "the cap is reported" "grep -q 'over the limit of 100' '$l/stderr'"
b=$(mkenv budget)
cp "$seed"/rules.d/*.md "$b/rules.d/"
code=0
bash_json 'pass personal/x' | python3 -S -c '
import sys
sys.path.insert(0, sys.argv[1])
import rules_gate
rules_gate.TOTAL_BUDGET_S = -1
sys.argv = ["x", sys.argv[2]]
sys.exit(rules_gate.main())' "$b/hooks" "$b/rules.d" >"$b/out" 2>"$b/stderr" || code=$?
check "spent budget: exits 0, runs no rule, says so" "[ $code = 0 ] && grep -q 'time budget spent' '$b/stderr' && ! jq -e '.hookSpecificOutput.permissionDecision' '$b/out' >/dev/null 2>&1"

echo "-- speed"
runs=20
payload="$(bash_json 'git status')"
start=$(now_ms)
for _ in $(seq "$runs"); do printf '%s' "$payload" | bash "$seed/hooks/rules-gate.sh" >/dev/null 2>&1; done
avg=$(( ($(now_ms) - start) / runs ))
if [ "$avg" -lt 150 ]; then echo "ok   rules-gate.sh [3 seed rules, git status] ${avg}ms avg over $runs runs"; else echo "FAIL rules-gate.sh avg ${avg}ms (want under 150)"; fail=1; fi

exit $fail
