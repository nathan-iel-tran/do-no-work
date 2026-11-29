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

echo "-- speed"
runs=20
payload="$(bash_json 'git status')"
start=$(now_ms)
for _ in $(seq "$runs"); do printf '%s' "$payload" | bash "$seed/hooks/rules-gate.sh" >/dev/null 2>&1; done
avg=$(( ($(now_ms) - start) / runs ))
if [ "$avg" -lt 150 ]; then echo "ok   rules-gate.sh [3 seed rules, git status] ${avg}ms avg over $runs runs"; else echo "FAIL rules-gate.sh avg ${avg}ms (want under 150)"; fail=1; fi

exit $fail
