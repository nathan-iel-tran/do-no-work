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

for tool in jq git cksum cat tr cut dirname id awk sed perl head basename mktemp; do
  real="$(command -v "$tool" || true)"
  [ -n "$real" ] || continue
  {
    echo '#!/bin/bash'
    echo "echo $tool >> \"\$SPAWN_LOG\""
    echo "exec $real \"\$@\""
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
  printf '%s' "$1" | env PATH="$tmp/shims:$PATH" bash "$HOOK" --baseline > "$tmp/out" 2> "$tmp/err"
  echo $?
}

spawned() { sort "$SPAWN_LOG" | uniq -c | sed 's/^ *//' | tr '\n' ',' ; }

expected_name() {
  local sid root sum
  sid="$(printf '%s\n' "$1" | tr -c 'A-Za-z0-9_-' '_')"
  sum="$(printf '%s' "$2" | cksum | cut -d' ' -f1)"
  printf '%s/claude-stop-gate-%s.base.%s' "$TMPDIR" "$sid" "$sum"
}

expected_content() {
  { printf '\n'; git -C "$1" rev-parse HEAD; } | cksum
}

bash_call() { printf '{"session_id":"%s","cwd":"%s","tool_name":"Bash","tool_input":{"command":"ls"}}' "$1" "$2"; }
edit_call() { printf '{"session_id":"%s","cwd":"%s","tool_name":"Write","tool_input":{"file_path":"%s"}}' "$1" "$2" "$3"; }

rc="$(run_hook "$(bash_call s1 "$repo")")"
file="$(expected_name s1 "$repo")"
expect "first Bash call exits 0" "$rc" 0
expect "first Bash call records the baseline under the original name" "$([ -f "$file" ] && echo yes)" yes
expect "baseline content is the tree fingerprint" "$(cat "$file" 2>/dev/null)" "$(expected_content "$repo")"
expect "first call is silent" "$(cat "$tmp/out" "$tmp/err")" ""

rc="$(run_hook "$(bash_call s1 "$repo")")"
expect "steady-state Bash call exits 0" "$rc" 0
expect "steady-state Bash call runs only jq, git and cksum once each" "$(spawned)" "1 cksum,1 git,1 jq,"
expect "steady-state call leaves the baseline alone" "$(cat "$file")" "$(expected_content "$repo")"

rc="$(run_hook "$(edit_call s1 "$repo" "$repo/x/y/new.txt")")"
expect "steady-state Write to a new nested file exits 0" "$rc" 0
expect "steady-state Write to a new nested file runs only jq, git and cksum" "$(spawned)" "1 cksum,1 git,1 jq,"

rc="$(run_hook "$(edit_call s1 "$repo" "$repo/a.txt")")"
expect "steady-state Edit of an existing file runs only jq, git and cksum" "$(spawned)" "1 cksum,1 git,1 jq,"

sid='a b/é'
rc="$(run_hook "$(edit_call "$sid" "$plain" "$repo/sub/dir/new.txt")")"
file2="$(expected_name "$sid" "$repo")"
expect "odd session id: exits 0" "$rc" 0
expect "odd session id: baseline name is the sanitised id plus the root checksum" "$([ -f "$file2" ] && echo yes)" yes
expect "odd session id: baseline content" "$(cat "$file2" 2>/dev/null)" "$(expected_content "$repo")"

rc="$(run_hook "$(bash_call s2 "$plain")")"
expect "cwd outside a repo exits 0" "$rc" 0
expect "cwd outside a repo records nothing" "$(find "$TMPDIR" -name 'claude-stop-gate-s2*' | wc -l | tr -d ' ')" 0

pad="$(head -c 9000 /dev/zero | tr '\0' x)"
rc="$(run_hook "$(printf '{"session_id":"long","cwd":"%s","tool_name":"Bash","tool_input":{"command":"%s"}}' "$repo" "$pad")")"
file3="$(expected_name long "$repo")"
expect "input over 8192 characters exits 0" "$rc" 0
expect "input over 8192 characters records the baseline" "$(cat "$file3" 2>/dev/null)" "$(expected_content "$repo")"
rc="$(run_hook "$(printf '{"session_id":"long","cwd":"%s","tool_name":"Bash","tool_input":{"command":"%s"}}' "$repo" "$pad")")"
expect "input over 8192 characters adds one cat for the rest of stdin" "$(spawned)" "1 cat,1 cksum,1 git,1 jq,"

: > "$SPAWN_LOG"
printf '{"session_id":"nul",\0"cwd":"%s","tool_name":"Bash","tool_input":{"command":"ls"}}' "$repo" | env PATH="$tmp/shims:$PATH" bash "$HOOK" --baseline > "$tmp/out" 2> "$tmp/err"
file4="$(expected_name nul "$repo")"
expect "input holding a NUL byte exits 0 and records the baseline" "$(cat "$file4" 2>/dev/null)" "$(expected_content "$repo")"

mkdir -p "$repo/sub/dir"
path_case() {
  local label="$1" sid="$2" cwd="$3" fp="$4" want="$5" from="${6:-$plain}" f
  f="$(expected_name "$sid" "$repo")"
  : > "$SPAWN_LOG"
  (cd "$from" && edit_call "$sid" "$cwd" "$fp" | env PATH="$tmp/shims:$PATH" bash "$HOOK" --baseline > "$tmp/out" 2> "$tmp/err")
  if [ "$want" = repo ]; then
    expect "$label" "$(cat "$f" 2>/dev/null)" "$(expected_content "$repo")"
  else
    expect "$label" "$([ -e "$f" ] && echo recorded || echo none)" none
  fi
}
path_case "trailing slashes on the directory path" p1 "$plain" "$repo/sub//" repo
path_case "double slash inside the path" p2 "$plain" "$repo/a//b.txt" repo
path_case "file under the filesystem root records nothing" p3 "$repo" "/new.txt" none
path_case "relative path resolved from the hook's directory" p4 "$plain" "dir/f.txt" repo "$repo/sub"
path_case "relative path with no directory falls back to cwd" p5 "$repo" "f.txt" repo "$plain"
path_case "leading dash directory falls back to cwd" p6 "$repo" "-x/y" repo "$plain"
path_case "deep missing directories walk up to the repo" p7 "$plain" "$repo/m/n/o/p.txt" repo

utf8="$(locale -a 2>/dev/null | grep -i -m1 'utf-*8' || true)"
sid='caf'"$(printf '\303\251')"
rc="$(LC_ALL=$utf8 run_hook "$(edit_call "$sid" "$repo" "$repo/a.txt")")"
expect "non-ASCII session id keeps the tr-based file name" "$(cat "$(LC_ALL=$utf8 expected_name "$sid" "$repo")" 2>/dev/null)" "$(expected_content "$repo")"

git init -q "$repo/nested"
: > "$SPAWN_LOG"
(cd "$plain" && edit_call p8 "$plain" "$repo/nested//" | env PATH="$tmp/shims:$PATH" bash "$HOOK" --baseline > "$tmp/out" 2> "$tmp/err")
expect "trailing slashes: a nested repo's parent directory is the outer repo" "$([ -e "$(expected_name p8 "$repo")" ] && echo outer)" outer
expect "trailing slashes: nothing is recorded for the nested repo" "$(find "$TMPDIR" -name 'claude-stop-gate-p8_.base.*' | wc -l | tr -d ' ')" 1

rc="$(run_hook 'not json')"
expect "malformed input falls back to the full parse and exits 0" "$rc" 0
expect "malformed input writes no stdout" "$(cat "$tmp/out")" ""

exit "$fail"
