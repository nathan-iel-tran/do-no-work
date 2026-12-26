#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
fail=0
tmp="$(mktemp -d)"
export TMPDIR="$tmp"
trap 'rm -rf "$tmp"' EXIT
export CLAUDE_GUARD_LOG="$tmp/guard-log.jsonl"
unset CLAUDE_STOP_GATE_CMD

git init -q "$tmp/clean"
git -C "$tmp/clean" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git init -q "$tmp/dirty"
git -C "$tmp/dirty" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo x > "$tmp/dirty/f.txt"
mkdir "$tmp/plain"

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

gate() {
  jq -n --arg d "$1" --argjson a "$2" '{cwd:$d,session_id:"s1",stop_hook_active:$a}' |
    bash "$HOOKS/stop-gate.sh" 2>/dev/null
}

check_gate() {
  local name="$1" want="$2" dir="$3" active="$4" cmd="$5" got
  got="$(CLAUDE_STOP_GATE_CMD="$cmd" gate "$dir" "$active" | jq -r '.decision // empty')"
  got="${got:-allow}"
  if [ "$got" = "$want" ]; then pass "$name"; else bad "$name -> $got (want $want)"; fi
}

check_gate "non-git dir allows"            allow "$tmp/plain" false "false"
check_gate "clean tree allows"             allow "$tmp/clean" false "false"
check_gate "dirty + passing cmd allows"    allow "$tmp/dirty" false "true"
check_gate "dirty + failing cmd blocks"    block "$tmp/dirty" false "echo boom; false"
reason="$(CLAUDE_STOP_GATE_CMD='echo boom; false' gate "$tmp/dirty" false | jq -r '.reason')"
case "$reason" in *boom*) pass "block reason carries output" ;; *) bad "block reason: $reason" ;; esac
check_gate "same failure under stop_hook_active allows" allow "$tmp/dirty" true "echo boom; false"
check_gate "different failure under stop_hook_active blocks" block "$tmp/dirty" true "echo other; false"

git init -q "$tmp/mine"
git -C "$tmp/mine" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo user-edit > "$tmp/mine/TODO.md"
baseline() {
  jq -n --arg d "$1" --arg f "${2:-}" '{cwd:$d,session_id:"s2",tool_input:(if $f == "" then {command:"git fetch"} else {file_path:$f} end)}' |
    bash "$HOOKS/stop-gate.sh" --baseline 2>/dev/null
}
gate2() {
  jq -n --arg d "$1" '{cwd:$d,session_id:"s2",stop_hook_active:false}' |
    CLAUDE_STOP_GATE_CMD="echo ran; false" bash "$HOOKS/stop-gate.sh" 2>/dev/null | jq -r '.decision // empty'
}
out="$(baseline "$tmp/mine")"
[ -z "$out" ] && pass "baseline prints nothing" || bad "baseline printed: $out"
[ -z "$(gate2 "$tmp/mine")" ] && pass "user-dirty tree untouched by session skips the check" || bad "user-dirty tree ran the check"
echo session-edit > "$tmp/mine/new.txt"
[ "$(gate2 "$tmp/mine")" = block ] && pass "session-edited tree runs the check" || bad "session-edited tree skipped the check"
git -C "$tmp/mine" -c user.name=t -c user.email=t@t add -A
baseline "$tmp/mine" >/dev/null
[ "$(gate2 "$tmp/mine")" = block ] && pass "baseline is not retaken after the first call" || bad "baseline moved"
mkdir "$tmp/other"; git init -q "$tmp/other"
git -C "$tmp/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo x > "$tmp/other/a.txt"
baseline "$tmp/plain" "$tmp/other/sub/dir/new.go"
[ -z "$(gate2 "$tmp/other")" ] && pass "baseline root comes from file_path, not cwd" || bad "file_path baseline ignored"
echo y > "$tmp/other/b.txt"
[ "$(gate2 "$tmp/other")" = block ] && pass "edit after file_path baseline runs the check" || bad "edit after baseline skipped"

jqshim="$tmp/jqshim"; mkdir -p "$jqshim"
printf '#!/bin/bash\necho call >> "%s"\nexec "%s" "$@"\n' "$tmp/jq.log" "$(command -v jq)" > "$jqshim/jq"
chmod +x "$jqshim/jq"
: > "$tmp/jq.log"
jq -n --arg d "$tmp/mine" '{cwd:$d,session_id:"s2",tool_input:{command:"git status"}}' |
  PATH="$jqshim:$PATH" bash "$HOOKS/stop-gate.sh" --baseline 2>/dev/null
calls=$(grep -c . "$tmp/jq.log" || true)
[ "$calls" = 1 ] && pass "baseline parses its input with one jq" || bad "baseline ran jq $calls times, want 1"
git init -q "$tmp/odd"
git -C "$tmp/odd" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo user-edit > "$tmp/odd/TODO.md"
jq -n --arg d "$tmp/odd" '{cwd:$d,session_id:"a b/c.d",tool_input:{command:"git status"}}' | bash "$HOOKS/stop-gate.sh" --baseline 2>/dev/null
got=$(jq -n --arg d "$tmp/odd" '{cwd:$d,session_id:"a b/c.d",stop_hook_active:false}' |
  CLAUDE_STOP_GATE_CMD="echo ran; false" bash "$HOOKS/stop-gate.sh" 2>/dev/null | jq -r '.decision // empty')
[ -z "$got" ] && pass "baseline and stop agree on a session id with odd characters" || bad "odd session id: stop ran the check ($got)"
mkdir -p "$tmp/sp/repo "
git init -q "$tmp/sp/repo "
git -C "$tmp/sp/repo " -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo user-edit > "$tmp/sp/repo /TODO.md"
jq -n --arg d "$tmp/sp/repo " '{cwd:$d,session_id:" pad ",tool_input:{command:"git status"}}' | bash "$HOOKS/stop-gate.sh" --baseline 2>/dev/null
got=$(jq -n --arg d "$tmp/sp/repo " '{cwd:$d,session_id:" pad ",stop_hook_active:false}' |
  CLAUDE_STOP_GATE_CMD="echo ran; false" bash "$HOOKS/stop-gate.sh" 2>/dev/null | jq -r '.decision // empty')
[ -z "$got" ] && pass "baseline keeps leading and trailing spaces in session id and cwd" || bad "padded session id or cwd: stop ran the check ($got)"

n=0
agree() {
  local name="$1" repo="$2" filter="$3" input sid got
  n=$((n + 1))
  input=$(jq -nc --arg r "$repo" --arg p "$tmp/plain" --arg n "$n" "$filter")
  printf '%s' "$input" | bash "$HOOKS/stop-gate.sh" --baseline 2>/dev/null
  got=$(printf '%s' "$input" | jq -c --arg r "$repo" '{session_id, cwd:$r, stop_hook_active:false}' |
    CLAUDE_STOP_GATE_CMD="echo ran; false" bash "$HOOKS/stop-gate.sh" 2>/dev/null | jq -r '.decision // empty')
  [ -z "$got" ] && pass "baseline and stop agree: $name" || bad "baseline and stop disagree: $name (stop ran the check: $got)"
}
mkrepo() {
  mkdir -p "$1"
  git init -q "$1"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  echo user-edit > "$1/TODO.md"
}
r="$tmp/a1/repo"; mkrepo "$r"
agree "newline inside session id" "$r" '{session_id:("a\nb" + $n), cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a2/nl
repo"; mkrepo "$r"
agree "newline inside cwd, file_path set" "$r" '{session_id:("s" + $n), cwd:$r, tool_input:{file_path:($r + "/TODO.md")}}'
r="$tmp/a3/repo"; mkrepo "$r"
agree "trailing newline in cwd, file_path in another repo" "$r" '{session_id:("s" + $n), cwd:($p + "\n"), tool_input:{file_path:($r + "/x.txt")}}'
r="$tmp/a4/repo"; mkrepo "$r"
agree "trailing newline in cwd only" "$r" '{session_id:("s" + $n), cwd:($r + "\n\n"), tool_input:{command:"ls"}}'
r="$tmp/a5/repo"; mkrepo "$r"
agree "numeric file_path" "$r" '{session_id:("s" + $n), cwd:$r, tool_input:{file_path:5}}'
r="$tmp/a6/repo"; mkrepo "$r"
agree "object file_path" "$r" '{session_id:("s" + $n), cwd:$r, tool_input:{file_path:{a:"/tmp"}}}'
r="$tmp/a7/repo"; mkrepo "$r"
agree "string tool_input" "$r" '{session_id:("s" + $n), cwd:$r, tool_input:"x"}'
r="$tmp/a8/t	ab"; mkrepo "$r"
agree "tabs in session id and cwd" "$r" '{session_id:("a\tb" + $n), cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a9/répo ✓"; mkrepo "$r"
agree "unicode session id and cwd" "$r" '{session_id:("sé✓" + $n), cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a10/repo"; mkrepo "$r"
agree "empty session id" "$r" '{session_id:"", cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a11/repo"; mkrepo "$r"
agree "missing session id" "$r" '{cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a12/repo"; mkrepo "$r"
agree "missing cwd, file_path set" "$r" '{session_id:("s" + $n), tool_input:{file_path:($r + "/TODO.md")}}'
r="$tmp/a13/repo"; mkrepo "$r"
agree "empty cwd and file_path in repo" "$r" '{session_id:("s" + $n), cwd:"", tool_input:{file_path:($r + "/new/dir/f.go")}}'
r="$tmp/a14/repo"; mkrepo "$r"
agree "NUL inside session id" "$r" '{session_id:("a\u0000b" + $n), cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a15/repo"; mkrepo "$r"
agree "numeric session id" "$r" '{session_id:($n | tonumber), cwd:$r, tool_input:{command:"ls"}}'
r="$tmp/a16/repo"; mkrepo "$r"
agree "newline in file_path" "$r" '{session_id:("s" + $n), cwd:$p, tool_input:{file_path:($r + "/a\nb.txt")}}'

mkdir -p "$tmp/dirty/.claude"
echo "echo filecmd; false" > "$tmp/dirty/.claude/stop-gate"
got="$(gate "$tmp/dirty" false | jq -r '.decision // empty')"
[ -z "$got" ] && pass "untrusted repo: .claude/stop-gate not run" || bad "untrusted repo ran repo command: $got"
git -C "$tmp/dirty" remote add origin https://github.com/someone-else/repo.git
got="$(CLAUDE_STOP_GATE_OWNERS="me" gate "$tmp/dirty" false | jq -r '.decision // empty')"
[ -z "$got" ] && pass "other owner: .claude/stop-gate not run" || bad "other owner ran repo command: $got"
git -C "$tmp/dirty" remote set-url origin git@github.com:me/repo.git
got="$(CLAUDE_STOP_GATE_OWNERS="org me" gate "$tmp/dirty" false | jq -r '.reason // empty')"
case "$got" in *filecmd*) pass "trusted owner: .claude/stop-gate used" ;; *) bad ".claude/stop-gate file: $got" ;; esac

lint() {
  jq -n --arg f "$1" --arg o "${2:-}" --arg n "${3:-}" '{tool_input:{file_path:$f,old_string:$o,new_string:$n}}' |
    bash "$HOOKS/protect-lint-config.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // empty'
}

check_lint() {
  local got
  got="$(lint "$2" "${3:-}" "${4:-}")"
  got="${got:-none}"
  if [ "$got" = "$1" ]; then pass "lint $2 -> $1"; else bad "lint $2 -> $got (want $1)"; fi
}

check_lint ask  /r/eslint.config.js
check_lint ask  /r/.eslintrc.json
check_lint ask  /r/.pre-commit-config.yaml
check_lint ask  /r/aiq-lint-baseline.json
check_lint ask  /r/some-baseline.json
check_lint none /r/src/app.ts
check_lint ask  /r/pyproject.toml '[tool.ruff]
select = ["E"]' '[tool.ruff]
select = []'
check_lint none /r/pyproject.toml '[project]
name = "a"' '[project]
name = "b"'
check_lint ask  /r/tsconfig.json '"strict": true' '"strict": false'
check_lint none /r/tsconfig.json '"target": "es2020"' '"target": "es2022"'

rc=$(jq -n '{tool_input:{file_path:"/r/pyproject.toml",content:"[tool.mypy]\nstrict=false\n"}}' | bash "$HOOKS/protect-lint-config.sh" | jq -r '.hookSpecificOutput.permissionDecision')
if [ "$rc" = ask ]; then pass "pyproject Write content with [tool.mypy] -> ask"; else bad "pyproject Write content -> $rc"; fi
echo "-- stop-gate fingerprint"
git init -q "$tmp/fp"
git -C "$tmp/fp" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
echo a > "$tmp/fp/f.txt"
runs="$tmp/runs"
fpgate() {
  jq -n --arg d "$tmp/fp" '{cwd:$d,session_id:"fp1",stop_hook_active:false}' |
    CLAUDE_STOP_GATE_CMD="echo r >> '$runs'; $1" bash "$HOOKS/stop-gate.sh" 2>/dev/null
}
count() { if [ -f "$runs" ]; then wc -l < "$runs" | tr -d ' '; else echo 0; fi; }
want_count() { local c; c="$(count)"; if [ "$c" = "$2" ]; then pass "$1"; else bad "$1: ran $c times, want $2"; fi; }
fpgate true >/dev/null; fpgate true >/dev/null
want_count "same tree twice runs the check once" 1
echo b >> "$tmp/fp/f.txt"; fpgate true >/dev/null
want_count "changed untracked file reruns" 2
echo new > "$tmp/fp/g.txt"; fpgate true >/dev/null
want_count "added untracked file reruns" 3
git -C "$tmp/fp" add -A; git -C "$tmp/fp" -c user.name=t -c user.email=t@t commit -q -m c
echo c >> "$tmp/fp/f.txt"; fpgate true >/dev/null
want_count "changed tracked file reruns" 4
fpgate true >/dev/null
want_count "unchanged tracked diff does not rerun" 4
echo d >> "$tmp/fp/f.txt"
r1="$(fpgate false | jq -r '.decision // empty')"; r2="$(fpgate false | jq -r '.decision // empty')"
want_count "failing run is not stored as green" 6
if [ "$r1" = block ] && [ "$r2" = block ]; then pass "failure blocks both times"; else bad "failure decisions: $r1 $r2"; fi
exit $fail
