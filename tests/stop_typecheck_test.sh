#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
fail=0
tmp="$(mktemp -d)"
NPM_CACHE="${npm_config_cache:-$HOME/.npm}"
export HOME="$tmp/home" TMPDIR="$tmp/tmp" XDG_RUNTIME_DIR="$tmp/run"
mkdir -p "$HOME" "$TMPDIR" "$XDG_RUNTIME_DIR" "$tmp/bin"
export CLAUDE_STOP_GATE_OWNERS="own"
unset CLAUDE_STOP_GATE_CMD

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
expect() { if eval "$2"; then pass "$1"; else bad "$1"; fi; }

cat > "$tmp/bin/ruff" <<STUB
#!/bin/bash
echo "ruff \$PWD \$*" >> "$tmp/ruff.log"
[ -s ruff-out ] || exit 0
cat ruff-out
exit 1
STUB
chmod +x "$tmp/bin/ruff"
export PATH="$tmp/bin:$PATH"

TSC_STUB="$tmp/tsc-stub"
cat > "$TSC_STUB" <<STUB
#!/bin/bash
echo "tsc \$PWD \$*" >> "$tmp/tsc.log"
[ -s tsc-out ] || exit 0
cat tsc-out
exit 2
STUB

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
  cp "$TSC_STUB" "$r/node_modules/.bin/tsc"
  chmod +x "$r/node_modules/.bin/tsc"
  commit "$r" init
  printf '%s' "$r"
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
# shellcheck disable=SC2034 # read by the eval in expect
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
expect "tsc ran with --noEmit -p ." 'grep -q -- "--noEmit -p \\." "$tmp/tsc.log"'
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
  # shellcheck disable=SC2034 # read by the eval in expect
  got="$(stop z1 "$real")"
  expect "real tsc: type error in edited file blocks" '[ "$(printf "%s" "$got" | jq -r .decision)" = block ] && printf "%s" "$got" | jq -r .reason | grep -q "TS2322"'
  echo 'export const s: number = 2;' > "$real/src/a.ts"
  expect "real tsc: fixed file allows" '[ "$(decision z1 "$real")" = allow ]'
else
  echo "skip real tsc (typescript not installable offline)"
fi
exit $fail
