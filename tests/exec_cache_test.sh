#!/bin/bash
# shellcheck disable=SC2016 # the dollar variables belong to the inner bash -c
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

eq_out() { [ "$1" = "$2" ]; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
. "$REPO/tests/exec_cache_lib.sh"

mkdir -p "$TMP/a" "$TMP/b" "$TMP/src"
printf '#!/bin/bash\necho one\n' >"$TMP/src/one"
printf '#!/bin/bash\necho two\n' >"$TMP/src/two"
cp "$TMP/src/one" "$TMP/src/one-copy"

fx_install "$TMP/src/one" "$TMP/a/tool"
fx_install "$TMP/src/one" "$TMP/b/tool"
fx_install "$TMP/src/one-copy" "$TMP/b/other"
fx_install "$TMP/src/two" "$TMP/a/two"
fx_install "$TMP/src/one" "$TMP/b"

check "a cached executable runs" eq_out "$("$TMP/a/tool")" one
check "a cache hit reuses the inode" [ "$TMP/a/tool" -ef "$TMP/b/tool" ]
check "the same content from another source reuses the inode" [ "$TMP/a/tool" -ef "$TMP/b/other" ]
check "a directory destination keeps the source name" [ "$TMP/b/one" -ef "$TMP/a/tool" ]
check "distinct content gets a distinct inode" [ ! "$TMP/a/tool" -ef "$TMP/a/two" ]
check "the distinct one runs" eq_out "$("$TMP/a/two")" two
check "the installed file is executable" [ -x "$TMP/a/tool" ]

if [ "$(id -u)" != 0 ]; then
  check "a write to a cached executable fails" bash -c '! { printf x >"$1"; } 2>/dev/null' _ "$TMP/a/tool"
  check "the failed write leaves the content" eq_out "$("$TMP/b/tool")" one
fi

fx_install "$TMP/src/two" "$TMP/a/tool"
check "installing over an existing path replaces it" eq_out "$("$TMP/a/tool")" two
check "the other link is untouched by the replacement" eq_out "$("$TMP/b/tool")" one

printf '#!/bin/bash\necho three\n' | fx_write "$TMP/a/three"
printf '#!/bin/bash\necho three\n' | fx_write "$TMP/b/three"
check "fx_write runs" eq_out "$("$TMP/a/three")" three
check "fx_write reuses the inode for equal content" [ "$TMP/a/three" -ef "$TMP/b/three" ]

fx_unshare "$TMP/b/three"
printf '#!/bin/bash\necho changed\n' >"$TMP/b/three"
check "an unshared copy is writable" eq_out "$("$TMP/b/three")" changed
check "unsharing leaves the other link alone" eq_out "$("$TMP/a/three")" three
check "an unshared copy has its own inode" [ ! "$TMP/a/three" -ef "$TMP/b/three" ]

check "the cache lives under TMP" [ -d "$TMP/.fxcache" ]

echo "$pass ok, $fail FAIL"
[ "$fail" = 0 ]
