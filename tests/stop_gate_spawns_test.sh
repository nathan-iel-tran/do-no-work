#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/stop-gate.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" TMPDIR="$tmp/tmp" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$HOME" "$TMPDIR" "$tmp/shims"
unset XDG_RUNTIME_DIR CLAUDE_STOP_GATE_CMD CLAUDE_STOP_GATE_OWNERS
SPAWN_LOG="$tmp/spawns.log"
export SPAWN_LOG

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
expect() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1 (got: $2 / want: $3)"; fi; }

for tool in jq git cksum cat tr cut dirname id; do
  real="$(command -v "$tool" || true)"
  [ -n "$real" ] || continue
  {
    echo '#!/bin/bash'
    echo "echo $tool >> \"\$SPAWN_LOG\""
    echo "exec \"$real\" \"\$@\""
  } > "$tmp/shims/$tool"
  chmod 755 "$tmp/shims/$tool"
done

repo="$tmp/repo"
plain="$tmp/plain"
mkdir -p "$repo" "$plain"
git init -q "$repo"
echo a > "$repo/a.txt"
git -C "$repo" -c user.name=t -c user.email=t@example.invalid add .
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -qm x
repo="$(cd "$repo" && git rev-parse --show-toplevel)"

run_hook() {
  : > "$SPAWN_LOG"
  printf '%s' "$2" | env PATH="$tmp/shims:$PATH" bash "$HOOK" "$1" > "$tmp/out" 2> "$tmp/err"
  echo $?
}
count() { grep -c -x "$1" "$SPAWN_LOG" | tr -d ' '; }

expected_name() {
  local sid sum
  sid="$(printf '%s\n' "$1" | tr -c 'A-Za-z0-9_-' '_')"
  sum="$(printf '%s' "$2" | cksum | cut -d' ' -f1)"
  printf '%s/claude-stop-gate-%s.base.%s' "$TMPDIR" "$sid" "$sum"
}
expected_content() { { printf '\n'; git -C "$1" rev-parse HEAD; } | cksum; }
bash_call() { printf '{"session_id":"%s","cwd":"%s","tool_name":"Bash","tool_input":{"command":"ls"}}' "$1" "$2"; }

run_hook --baseline "$(bash_call plain-1_x "$repo")" > /dev/null
file="$(expected_name plain-1_x "$repo")"
expect "plain session id: baseline recorded under the original name" "$(cat "$file" 2>/dev/null)" "$(expected_content "$repo")"
run_hook --baseline "$(bash_call plain-1_x "$repo")" > /dev/null
expect "plain session id steady state: no tr" "$(count tr)" 0
expect "plain session id steady state: no cut" "$(count cut)" 0
expect "baseline steady state: no id" "$(count id)" 0
expect "baseline steady state: still one jq, git and cksum" "$(count jq)$(count git)$(count cksum)" 111
expect "baseline steady state: input still read by cat" "$(count cat)" 1

for sid in 'a b' 'é' 'x/y' 'c.d' '' 'a-b_c9Z'; do
  run_hook --baseline "$(bash_call "$sid" "$repo")" > /dev/null
  expect "session '$sid': baseline name and content" "$(cat "$(expected_name "$sid" "$repo")" 2>/dev/null)" "$(expected_content "$repo")"
done
run_hook --baseline "$(bash_call 'odd id' "$repo")" > /dev/null
expect "odd session id still goes through tr" "$(count tr)" 1
expect "odd session id: no cut" "$(count cut)" 0

run_hook --baseline "$(bash_call nonrepo "$plain")" > /dev/null
expect "cwd outside a repo: no id, no cut" "$(count id)$(count cut)" 00

rc="$(run_hook "" "$(bash_call stop1 "$repo")")"
expect "Stop path on a clean repo exits 0" "$rc" 0
expect "Stop path still runs id for the accumulator path" "$(count id)" 1

exit "$fail"
