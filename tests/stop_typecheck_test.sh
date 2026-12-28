#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the eval in expect
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
fail=0
tmp="$(mktemp -d)"
NPM_CACHE="${npm_config_cache:-$HOME/.npm}"
export HOME="$tmp/home" TMPDIR="$tmp/tmp" XDG_RUNTIME_DIR="$tmp/run"
mkdir -p "$HOME" "$TMPDIR" "$XDG_RUNTIME_DIR" "$tmp/bin"
export CLAUDE_STOP_GATE_OWNERS="own"
unset CLAUDE_STOP_GATE_CMD

if [ ! -x "$STUB_SHIM_BIN" ]; then
  stub_build_shim "$tmp/stub-shim"
  STUB_SHIM_BIN="$tmp/stub-shim"
fi

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
expect() { if eval "$2"; then pass "$1"; else bad "$1"; fi; }

stub_install "$tmp/bin" ruff <<STUB
echo "ruff \$PWD \$*" >> "$tmp/ruff.log"
[ -s ruff-out ] || exit 0
cat ruff-out
exit 1
STUB
export PATH="$tmp/bin:$PATH"

tsc_stub() {
  stub_install "$1" tsc <<STUB
echo "tsc \$PWD \$*" >> "$tmp/tsc.log"
[ -s tsc-out ] || exit 0
cat tsc-out
exit 2
STUB
}

commit() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@t commit -q -m "${2:-c}"; }

mkrepo() {
  local r="$tmp/$1"
  git init -q "$r"
  git -C "$r" remote add origin https://github.com/own/r.git
  mkdir -p "$r/src" "$r/node_modules/.bin"
  echo node_modules > "$r/.gitignore"
  echo '{}' > "$r/tsconfig.json"
  echo 'export {}' > "$r/src/a.ts"
  echo 'export {}' > "$r/src/other.ts"
  : > "$r/tsc-out"
  tsc_stub "$r/node_modules/.bin"
  commit "$r" init
  (cd -P "$r" && pwd -P)
}

accumulate() {
  jq -n --arg s "$1" --arg d "$2" --arg f "$3" '{session_id:$s,cwd:$d,tool_input:{file_path:$f}}' |
    bash "$HOOKS/edit-accumulator.sh"
}

stop() {
  jq -n --arg s "$1" --arg d "$2" '{session_id:$s,cwd:$d,stop_hook_active:false}' |
    bash "$HOOKS/stop-gate.sh" 2>"$tmp/err"
}

decision() {
  local d
  d="$(stop "$1" "$2" | jq -r '.decision // empty')"
  printf '%s' "${d:-allow}"
}

echo "-- edit-accumulator"
repo="$(mkrepo acc)"
out="$(accumulate s1 "$repo" "$repo/src/a.ts"; accumulate s1 "$repo" "$repo/src/a.ts"; accumulate s1 "$repo" src/other.ts)"
expect "accumulator prints nothing" '[ -z "$out" ]'
expect "records each path once, relative made absolute" '[ "$(sort "$XDG_RUNTIME_DIR/claude-edited-s1_" | tr "\n" " ")" = "$repo/src/a.ts $repo/src/other.ts " ]'
accumulate s2 "$repo" "$repo/src/a.ts"
expect "sessions are separate" '[ "$(grep -c "" "$XDG_RUNTIME_DIR/claude-edited-s2_")" = 1 ]'
rc=0
echo '{"session_id":"s3","tool_input":{}}' | bash "$HOOKS/edit-accumulator.sh" >"$tmp/o" 2>&1 || rc=$?
expect "no file_path: silent exit 0" '[ "$rc" = 0 ] && [ ! -s "$tmp/o" ] && [ ! -e "$XDG_RUNTIME_DIR/claude-edited-s3_" ]'

echo "-- tsc at stop"
repo="$(mkrepo tsc1)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: Type string is not assignable to type number.' > "$repo/tsc-out"
accumulate t1 "$repo" "$repo/src/a.ts"
: > "$tmp/tsc.log"
got="$(stop t1 "$repo")"
expect "new error in edited file blocks" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ]'
expect "block reason names the check and the error" 'printf "%s" "$got" | jq -r .reason | grep -q "type/lint check of edited files failed" && printf "%s" "$got" | jq -r .reason | grep -q "TS2322"'
expect "tsc ran with --noEmit -p . and its build info outside the repo" 'grep -q -- "--noEmit .*--tsBuildInfoFile .* -p \\." "$tmp/tsc.log" && ! grep -q -- "--tsBuildInfoFile $repo" "$tmp/tsc.log"'
expect "accumulator kept after a blocked stop" '[ -s "$XDG_RUNTIME_DIR/claude-edited-t1_" ]'
: > "$repo/tsc-out"
expect "clean after the fix allows" '[ "$(decision t1 "$repo")" = allow ]'
expect "accumulator cleared after a clean stop" '[ ! -s "$XDG_RUNTIME_DIR/claude-edited-t1_" ]'

repo="$(mkrepo tsc2)"
echo 'src/a.ts(9,1): error TS2322: old bad.' > "$repo/tsc-out"
commit "$repo" preexisting
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: old bad.' > "$repo/tsc-out"
accumulate t2 "$repo" "$repo/src/a.ts"
expect "pre-existing error (line moved) allows" '[ "$(decision t2 "$repo")" = allow ]'
echo 'src/a.ts(3,5): error TS2322: old bad.
src/a.ts(7,1): error TS2304: brand new.' > "$repo/tsc-out"
accumulate t2 "$repo" "$repo/src/a.ts"
got="$(stop t2 "$repo")"
expect "only the new error blocks" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && ! printf "%s" "$got" | jq -r .reason | grep -q "old bad" && printf "%s" "$got" | jq -r .reason | grep -q "brand new"'

repo="$(mkrepo tsc3)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/other.ts(1,1): error TS2322: elsewhere.' > "$repo/tsc-out"
accumulate t3 "$repo" "$repo/src/a.ts"
expect "error in a file the session did not edit allows" '[ "$(decision t3 "$repo")" = allow ]'

repo="$(mkrepo tsc4)"
echo '// edit' >> "$repo/src/a.ts"
echo 'error TS5083: Cannot read file tsconfig.json.' > "$repo/tsc-out"
accumulate t4 "$repo" "$repo/src/a.ts"
expect "new error without a file path blocks" '[ "$(decision t4 "$repo")" = block ]'

repo="$(mkrepo tsc5)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(1,1): error TS1: x.' > "$repo/tsc-out"
mv "$repo/node_modules" "$tmp/nm-moved"
accumulate t5 "$repo" "$repo/src/a.ts"
expect "missing tsc allows" '[ "$(decision t5 "$repo")" = allow ]'
expect "missing tsc leaves one stderr note" '[ "$(grep -c "no node_modules/.bin/tsc" "$tmp/err")" = 1 ]'

repo="$(mkrepo tsc6)"
mkdir -p "$repo/pkg/b/src" "$repo/pkg/c"
echo '{}' > "$repo/pkg/b/tsconfig.json"
echo '{}' > "$repo/pkg/c/tsconfig.json"
echo 'export {}' > "$repo/pkg/b/src/x.ts"
echo 'export {}' > "$repo/pkg/b/src/y.ts"
echo 'export {}' > "$repo/pkg/c/z.ts"
commit "$repo" pkgs
for f in src/a.ts pkg/b/src/x.ts pkg/b/src/y.ts pkg/c/z.ts; do echo '// e' >> "$repo/$f"; accumulate t6 "$repo" "$repo/$f"; done
: > "$tmp/tsc.log"
decision t6 "$repo" >/dev/null
expect "one tsc run per distinct tsconfig" '[ "$(grep -c "" "$tmp/tsc.log")" = 3 ]'

repo="$(mkrepo tsc7)"
git -C "$repo" remote set-url origin https://github.com/stranger/r.git
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(1,1): error TS1: x.' > "$repo/tsc-out"
accumulate t7 "$repo" "$repo/src/a.ts"
: > "$tmp/tsc.log"
expect "untrusted repo: edited-file check not run" '[ "$(decision t7 "$repo")" = allow ] && [ ! -s "$tmp/tsc.log" ]'

repo="$(mkrepo tsc8)"
echo 'export const n = 1;' > "$repo/src/new.ts"
echo 'src/new.ts(1,1): error TS1: in a new file.' > "$repo/tsc-out"
accumulate t8 "$repo" "$repo/src/new.ts"
expect "untracked new file with errors blocks" '[ "$(decision t8 "$repo")" = block ]'

repo="$(mkrepo tsc9)"
echo '// edit' >> "$repo/src/a.ts"
accumulate t9 "$repo" "$repo/src/a.ts"
echo 'src/a.ts(1,1): error TS1: x.' > "$repo/tsc-out"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -am wip
expect "clean tree after a commit allows and clears the accumulator" '[ "$(decision t9 "$repo")" = allow ] && [ ! -s "$XDG_RUNTIME_DIR/claude-edited-t9_" ]'

echo "-- ruff at stop"
mkpy() {
  local r
  r="$(mkrepo "$1")"
  printf '[tool.ruff]\nline-length = 100\n' > "$r/pyproject.toml"
  echo 'x = 1' > "$r/app.py"
  : > "$r/ruff-out"
  commit "$r" py
  printf '%s' "$r"
}
repo="$(mkpy py1)"
echo 'y = 2' >> "$repo/app.py"
echo 'app.py:2:1: F401 unused import' > "$repo/ruff-out"
accumulate r1 "$repo" "$repo/app.py"
: > "$tmp/ruff.log"
got="$(stop r1 "$repo")"
expect "new ruff finding blocks" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && printf "%s" "$got" | jq -r .reason | grep -q "F401"'
expect "ruff runs with --no-cache on the edited file" 'grep -q -- "--no-cache .* -- app.py" "$tmp/ruff.log"'
: > "$repo/ruff-out"
expect "ruff clean allows" '[ "$(decision r1 "$repo")" = allow ]'

repo="$(mkpy py2)"
echo 'app.py:1:1: E501 long line' > "$repo/ruff-out"
commit "$repo" preexisting
echo 'y = 2' >> "$repo/app.py"
echo 'app.py:2:1: E501 long line' > "$repo/ruff-out"
accumulate r2 "$repo" "$repo/app.py"
expect "pre-existing ruff finding allows" '[ "$(decision r2 "$repo")" = allow ]'

repo="$(mkpy py3)"
: > "$repo/pyproject.toml"
echo 'y = 2' >> "$repo/app.py"
echo 'app.py:2:1: F401 unused import' > "$repo/ruff-out"
accumulate r3 "$repo" "$repo/app.py"
: > "$tmp/ruff.log"
expect "ruff not configured: not run" '[ "$(decision r3 "$repo")" = allow ] && [ ! -s "$tmp/ruff.log" ]'

echo "-- uv project test command"
stub_install "$tmp/bin" uv <<STUB
echo "uv \$*" >> "$tmp/uv.log"
exit 1
STUB
repo="$(mkpy uv1)"
printf '[dependency-groups]\ndev = ["pytest>=8"]\n' > "$repo/pyproject.toml"
: > "$repo/uv.lock"
commit "$repo" uv
echo 'y = 2' >> "$repo/app.py"
: > "$tmp/uv.log"
got="$(stop u1 "$repo")"
expect "uv.lock repo runs pytest through uv and blocks on failure" 'grep -q "^uv run --frozen pytest -q -x" "$tmp/uv.log" && [ "$(printf "%s" "$got" | jq -r .decision)" = block ]'
plain_repo="$(mkpy uv2)"
printf '[dependency-groups]\ndev = ["pytest>=8"]\n' > "$plain_repo/pyproject.toml"
commit "$plain_repo" nouv
echo 'y = 2' >> "$plain_repo/app.py"
: > "$tmp/uv.log"
got="$(stop u2 "$plain_repo")"
expect "no uv.lock keeps python3 -m pytest" '[ ! -s "$tmp/uv.log" ] && printf "%s" "$got" | jq -r .reason | grep -q "python3 -m pytest"'

repo="$(mkpy py4)"
echo 'y = 2' >> "$repo/app.py"
echo 'app.py:2:1: F401 unused import' > "$repo/ruff-out"
accumulate r4 "$repo" "$repo/app.py"
path_without() {
  local d out="" IFS=:
  for d in $PATH; do
    [ -x "$d/$1" ] || out="${out:+$out:}$d"
  done
  printf '%s' "$out"
}
mkdir -p "$tmp/jqbin"
ln -sf "$(command -v jq)" "$tmp/jqbin/jq"
got="$(PATH="$tmp/jqbin:$(path_without ruff)" decision r4 "$repo")"
expect "missing ruff allows with one stderr note" '[ "$got" = allow ] && [ "$(grep -c "ruff not on PATH" "$tmp/err")" = 1 ]'

echo "-- hardening"
crash_stub() {
  printf 'echo "tsc \$PWD \$*" >> "%s"\n%s\n' "$tmp/tsc.log" "$2" | stub_install "$1/node_modules/.bin" tsc
}
dec_of() { printf '%s' "$1" | jq -r '.decision // empty'; }
msg_of() { printf '%s' "$1" | jq -r '.systemMessage // empty'; }

repo="$(mkrepo crash1)"
echo '// edit' >> "$repo/src/a.ts"
crash_stub "$repo" 'echo "Segmentation fault" >&2; exit 139'
accumulate k1 "$repo" "$repo/src/a.ts"
got="$(stop k1 "$repo")"
expect "crashed tsc does not block" '[ -z "$(dec_of "$got")" ]'
expect "crashed tsc is reported in systemMessage" 'msg_of "$got" | grep -q "tsc crashed.*exit 139"'

repo="$(mkrepo crash2)"
echo '// edit' >> "$repo/src/a.ts"
crash_stub "$repo" 'echo "boom without diagnostics"; exit 1'
accumulate k2 "$repo" "$repo/src/a.ts"
got="$(stop k2 "$repo")"
expect "non-zero exit without diagnostics is a crash, not a block" 'msg_of "$got" | grep -q "tsc crashed" && [ -z "$(dec_of "$got")" ]'

repo="$(mkrepo crash3)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: current finding.' > "$repo/tsc-out"
crash_stub "$repo" 'case "$PWD" in */base|*/base/*) exit 139 ;; esac; cat tsc-out; exit 2'
accumulate k3 "$repo" "$repo/src/a.ts"
got="$(stop k3 "$repo")"
expect "crashed base run does not hide current findings" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && printf "%s" "$got" | jq -r .reason | grep -q "current finding"'

repo="$(mkrepo slow1)"
echo '// edit' >> "$repo/src/a.ts"
crash_stub "$repo" 'sleep 30 & echo $! > "'"$tmp"'/slow.pid"; wait'
accumulate sl1 "$repo" "$repo/src/a.ts"
got="$(CLAUDE_STOP_TYPECHECK_TIMEOUT=1 stop sl1 "$repo")"
sleep 1
expect "slow tool: blocked with a timeout reason" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && printf "%s" "$got" | jq -r .reason | grep -q "timed out after 1s"'
expect "slow tool: child process group is killed" '! kill -0 "$(cat "$tmp/slow.pid")" 2>/dev/null'
expect "Stop hook timeout covers both limits" '[ "$(jq -r "[.hooks.Stop[].hooks[] | select(.command | test(\"stop-gate.sh\")) | .timeout] | first" "$REPO/claude/settings.example.json")" -ge 210 ]'

repo_a="$(mkrepo xa)"
repo_b="$(mkrepo xb)"
echo '// e' >> "$repo_a/src/a.ts"
echo '// e' >> "$repo_b/src/a.ts"
accumulate x1 "$repo_a" "$repo_a/src/a.ts"
accumulate x1 "$repo_b" "$repo_b/src/a.ts"
decision x1 "$repo_a" >/dev/null
expect "stop in one repo keeps the other repo's entries" 'grep -qxF "$repo_b/src/a.ts" "$XDG_RUNTIME_DIR/claude-edited-x1_" && ! grep -qF "$repo_a/" "$XDG_RUNTIME_DIR/claude-edited-x1_"'
accumulate x1 "$repo_a" "$repo_a/src/a.ts"
commit "$repo_b" finished
decision x1 "$repo_b" >/dev/null
expect "clean-tree stop drops only its own repo" 'grep -qxF "$repo_a/src/a.ts" "$XDG_RUNTIME_DIR/claude-edited-x1_" && ! grep -qF "$repo_b/" "$XDG_RUNTIME_DIR/claude-edited-x1_"'

repo="$(mkrepo loop1)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: stuck.' > "$repo/tsc-out"
accumulate lp "$repo" "$repo/src/a.ts"
first="$(stop lp "$repo")"
retry="$(jq -n --arg d "$repo" '{session_id:"lp",cwd:$d,stop_hook_active:true}' | bash "$HOOKS/stop-gate.sh" 2>/dev/null)"
expect "edited-file failure blocks the first stop" '[ "$(printf "%s" "$first" | jq -r .decision)" = block ]'
expect "same failure on the active retry is let through with a message" '[ -z "$(dec_of "$retry")" ] && msg_of "$retry" | grep -q "same failure after a retry"'
echo 'src/a.ts(4,1): error TS2304: different.' > "$repo/tsc-out"
other="$(jq -n --arg d "$repo" '{session_id:"lp",cwd:$d,stop_hook_active:true}' | bash "$HOOKS/stop-gate.sh" 2>/dev/null)"
expect "a different failure on the active retry blocks again" '[ "$(printf "%s" "$other" | jq -r .decision)" = block ]'

repo="$(mkrepo "we#ir&d")"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: odd path.' > "$repo/tsc-out"
accumulate w1 "$repo" "$repo/src/a.ts"
expect "repo path with # and & still blocks on a new error" '[ "$(decision w1 "$repo")" = block ]'
: > "$repo/tsc-out"
expect "repo path with # and & allows when clean" '[ "$(decision w1 "$repo")" = allow ]'

echo "-- symlinked paths"
real_repo="$(mkrepo lnk-real)"
ln -s "$real_repo" "$tmp/lnk"
echo '// edit' >> "$real_repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: via link.' > "$real_repo/tsc-out"
accumulate ln1 "$tmp/lnk" "$tmp/lnk/src/a.ts"
accumulate ln1 "$tmp/lnk" "$tmp/lnk/src/brand/new.ts"
expect "symlinked repo path is recorded as the physical path" 'grep -qxF "$real_repo/src/a.ts" "$XDG_RUNTIME_DIR/claude-edited-ln1_" && grep -qxF "$real_repo/src/brand/new.ts" "$XDG_RUNTIME_DIR/claude-edited-ln1_"'
expect "stop through a symlinked cwd still checks the edited file" '[ "$(decision ln1 "$tmp/lnk")" = block ]'

echo "-- accumulator location"
repo="$(mkrepo loc1)"
echo '// edit' >> "$repo/src/a.ts"
echo 'src/a.ts(3,5): error TS2322: no xdg.' > "$repo/tsc-out"
uid="$(id -u)"
jq -n --arg s u1 --arg d "$repo" --arg f "$repo/src/a.ts" '{session_id:$s,cwd:$d,tool_input:{file_path:$f}}' |
  env -u XDG_RUNTIME_DIR bash "$HOOKS/edit-accumulator.sh"
expect "no XDG_RUNTIME_DIR: per-user dir under TMPDIR, mode 700" '[ -s "$TMPDIR/claude-$uid/claude-edited-u1_" ] && [ "$(stat -c %a "$TMPDIR/claude-$uid" 2>/dev/null || stat -f %Lp "$TMPDIR/claude-$uid")" = 700 ]'
got="$(jq -n --arg d "$repo" '{session_id:"u1",cwd:$d,stop_hook_active:false}' | env -u XDG_RUNTIME_DIR bash "$HOOKS/stop-gate.sh" 2>/dev/null)"
expect "stop-gate reads the per-user location" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ]'

repo="$(mkrepo sym1)"
echo '// edit' >> "$repo/src/a.ts"
printf 'victim\n' > "$tmp/victim"
ln -s "$tmp/victim" "$XDG_RUNTIME_DIR/claude-edited-sy_"
accumulate sy "$repo" "$repo/src/a.ts"
decision sy "$repo" >/dev/null
commit "$repo" sym
decision sy "$repo" >/dev/null
expect "symlinked accumulator is never written or truncated" '[ "$(cat "$tmp/victim")" = victim ]'

echo "-- real tsc"
real="$tmp/real-ts"
mkdir -p "$real"
if (cd "$real" && echo '{"private":true}' > package.json && npm i typescript@5 --offline --cache "$NPM_CACHE" --no-audit --no-fund >/dev/null 2>&1) && [ -x "$real/node_modules/.bin/tsc" ]; then
  git init -q "$real"
  git -C "$real" remote add origin https://github.com/own/r.git
  echo node_modules > "$real/.gitignore"
  echo '{"compilerOptions":{"strict":true,"noEmit":true,"target":"es2020","module":"esnext","moduleResolution":"bundler"},"include":["src"]}' > "$real/tsconfig.json"
  mkdir "$real/src"
  echo 'export const n: number = 1;' > "$real/src/a.ts"
  commit "$real" init
  echo 'export const s: number = "str";' >> "$real/src/a.ts"
  accumulate z1 "$real" "$real/src/a.ts"
    got="$(stop z1 "$real")"
  expect "real tsc: type error in edited file blocks" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && printf "%s" "$got" | jq -r .reason | grep -q "TS2322"'
  echo 'export const s: number = 2;' > "$real/src/a.ts"
  expect "real tsc: fixed file allows" '[ "$(decision z1 "$real")" = allow ]'
  echo '{"compilerOptions":{"strict":true,"incremental":true,"target":"es2020","module":"esnext","moduleResolution":"bundler"},"include":["src"]}' > "$real/tsconfig.json"
  echo 'export const m: number = 3;' > "$real/src/a.ts"
  commit "$real" incr
  echo '// edit' >> "$real/src/a.ts"
  accumulate z2 "$real" "$real/src/a.ts"
  decision z2 "$real" >/dev/null
  expect "real tsc with incremental: no tsbuildinfo written into the repo" '[ -z "$(find "$real" -name "*.tsbuildinfo" -not -path "*/node_modules/*")" ]'
else
  echo "skip real tsc (typescript not installable offline)"
fi
exit $fail
