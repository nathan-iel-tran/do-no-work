#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0
fail=0
check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

mkdir "$TMP/bin"
stub_install "$TMP/bin" fakecmd <<'BODY'
#!/bin/bash
printf 'argc=%s\n' "$#"
for a in "$@"; do printf 'arg=<%s>\n' "$a"; done
printf 'stdin=%s\n' "$(cat)"
printf 'err-line\n' >&2
exit "${STUB_RC:-0}"
BODY

first_two() { head -c 2 "$1"; }
check "installed stub is not a script" test "$(first_two "$TMP/bin/fakecmd")" != '#!'
check "installed stub is executable" test -x "$TMP/bin/fakecmd"
check "the body lives beside it" test -f "$TMP/bin/.stub/fakecmd"

out="$(printf 'hello\nworld' | "$TMP/bin/fakecmd" one "two words" '' 2>"$TMP/err")"
check "args pass through, empty ones included" test "$(printf '%s\n' "$out" | grep -c '^arg=')" = 3
check "argument with spaces stays one argument" grep -qx 'arg=<two words>' <<<"$out"
check "stdin passes through" grep -q '^stdin=hello' <<<"$out"
check "stderr passes through" grep -qx 'err-line' "$TMP/err"

STUB_RC=7 "$TMP/bin/fakecmd" </dev/null >/dev/null 2>&1
check "exit code passes through" test "$?" = 7

PATH="$TMP/bin:$PATH" fakecmd by-name </dev/null >"$TMP/byname" 2>/dev/null
check "runs by name through PATH" grep -qx 'arg=<by-name>' "$TMP/byname"

stub_install "$TMP/bin" fakecmd <<'BODY'
echo second
BODY
check "reinstall replaces the body" test "$("$TMP/bin/fakecmd")" = second

stub_install "$TMP/bin" other <<'BODY'
echo other
BODY
check "two stubs keep separate bodies" test "$("$TMP/bin/other")-$("$TMP/bin/fakecmd")" = other-second

inode() { ls -i "$1" | awk '{print $1}'; }
check "the stub is a hard link to the shim" test "$(inode "$TMP/bin/fakecmd")" = "$(inode "$STUB_SHIM_BIN")"
mkdir "$TMP/pre"
pre_shim="$TMP/pre-shim"
stub_build_shim "$pre_shim"
pre_result="$(STUB_SHIM_BIN="$pre_shim" bash -c '. "$1"; stub_install "$2" p <<<"echo pre"; echo "$STUB_SHIM_BIN"' _ "$STUB_LIB_DIR/stub_lib.sh" "$TMP/pre")"
check "an exported STUB_SHIM_BIN is reused, not rebuilt" test "$pre_result" = "$pre_shim"
check "a reused shim leaves no per-dir shim behind" test -z "$(ls -A "$TMP/pre/.stub" | grep '^\.shim' || true)"
check "the reused shim is the one linked" test "$(inode "$TMP/pre/p")" = "$(inode "$pre_shim")"

mkdir "$TMP/xdev"
xdev_install() (
  ln() { return 1; }
  stub_install "$TMP/xdev" x <<<"echo copied"
)
xdev_install
check "when ln fails the shim is copied instead" test "$("$TMP/xdev/x")" = copied
check "the copy is its own file" test "$(inode "$TMP/xdev/x")" != "$(inode "$STUB_SHIM_BIN")"

nocc="$TMP/nocc"
mkdir "$nocc"
ln -s "$(command -v bash)" "$nocc/bash"
ln -s "$(command -v mkdir)" "$nocc/mkdir"
ln -s "$(command -v cat)" "$nocc/cat"
ln -s "$(command -v dirname)" "$nocc/dirname"
ln -s "$(command -v rm)" "$nocc/rm"
run_without_cc() {
  STUB_SHIM_BIN="" PATH="$nocc" "$nocc/bash" -c '. "$1"; stub_install "$2" x <<<"echo hi"' _ "$STUB_LIB_DIR/stub_lib.sh" "$TMP/nocc-out" 2>"$TMP/nocc.err"
}
no_compiler_fails() { ! run_without_cc; }
check "no compiler fails loudly" no_compiler_fails
check "the failure names the missing compiler" grep -q 'no C compiler' "$TMP/nocc.err"
check "no script fallback was installed" test ! -e "$TMP/nocc-out/x"

echo "$pass ok, $fail FAIL"
[ "$fail" = 0 ]
