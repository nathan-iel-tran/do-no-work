#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/scripts/claude-review-jq-compile.sh"
LIB="$REPO/scripts/claude-review-lib"
OLD_SYNTAX="$REPO/tests/fixtures/jq-1.7-syntax"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/good" "$TMP/broken" "$TMP/defs"
printf '$name | ascii_upcase\n' > "$TMP/good/uses-var.jq"
printf 'def helper: . + 1;\n' > "$TMP/good/defs-only.jq"
printf '{a: 1\n' > "$TMP/broken/open-object.jq"
printf '. | | .\n' > "$TMP/broken/double-pipe.jq"

check "the claude-review lib compiles" "'$SCRIPT' '$LIB' > '$TMP/lib.out' 2>&1"
check "a lib file that needs --arg variables or only defines functions compiles" "'$SCRIPT' '$TMP/good' > '$TMP/good.out' 2>&1"
check "a syntax error fails" "! '$SCRIPT' '$TMP/broken' > '$TMP/broken.out' 2>&1"
check "each broken file is named" "grep -q 'open-object.jq' '$TMP/broken.out' && grep -q 'double-pipe.jq' '$TMP/broken.out'"
check "the report ends with the error total" "tail -n 1 '$TMP/broken.out' | grep -Eq '^2 file\(s\) failed'"
mkdir -p "$TMP/unreadable/dir.jq"
check "a .jq entry jq cannot read (exit 2) fails" "! '$SCRIPT' '$TMP/unreadable' > '$TMP/unreadable.out' 2>&1"
check "a lib with no jq files fails" "! '$SCRIPT' '$TMP/defs' > '$TMP/empty.out' 2>&1"
check "a missing jq binary fails" "! JQ='$TMP/no-such-jq' '$SCRIPT' '$LIB' > '$TMP/nojq.out' 2>&1"
check "the wrong jq version fails when one is required" "! JQ_EXPECT_VERSION=jq-0.0.1 '$SCRIPT' '$LIB' > '$TMP/ver.out' 2>&1"
check "the version failure names both versions" "grep -q 'jq-0.0.1' '$TMP/ver.out' && grep -q \"\$(jq --version)\" '$TMP/ver.out'"
check "the matching jq version passes" "JQ_EXPECT_VERSION=\"\$(jq --version)\" '$SCRIPT' '$LIB' > '$TMP/okver.out' 2>&1"

if [ -n "${JQ_171:-}" ]; then
  check "jq 1.7.1 is the binary under test" "[ \"\$('$JQ_171' --version)\" = jq-1.7.1 ]"
  check "the lib compiles under jq 1.7.1" "JQ='$JQ_171' JQ_EXPECT_VERSION=jq-1.7.1 '$SCRIPT' '$LIB' > '$TMP/171.out' 2>&1"
  check "the old object-value syntax fails under jq 1.7.1" "! JQ='$JQ_171' JQ_EXPECT_VERSION=jq-1.7.1 '$SCRIPT' '$OLD_SYNTAX' > '$TMP/old171.out' 2>&1"
  check "the old syntax is counted as syntax errors" "grep -q 'syntax error' '$TMP/old171.out'"
else
  echo "skip jq 1.7.1 checks (set JQ_171 to a jq 1.7.1 binary; CI does)"
fi

exit "$fail"
