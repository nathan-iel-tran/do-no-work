#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/scripts/claude-review-lib"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

# shellcheck source=/dev/null
. "$LIB/policy.sh"

nocase_state() { if shopt -q nocasematch; then echo on; else echo off; fi; }

shopt -u nocasematch
check "nocase matches a differently cased path" 'glob_match_nocase "SRC/Auth/X.ts" "src/auth/**"'
check "nocase leaves nocasematch off after a match" '[ "$(nocase_state)" = off ]'
check "nocase rejects an unrelated path" '! glob_match_nocase "docs/readme.md" "src/auth/**"'
check "nocase leaves nocasematch off after a miss" '[ "$(nocase_state)" = off ]'
check "case-sensitive glob_match still rejects a cased path" '! glob_match "SRC/Auth/X.ts" "src/auth/**"'
check "case-sensitive glob_match accepts the exact case" 'glob_match "src/auth/x.ts" "src/auth/**"'

shopt -s nocasematch
check "nocase still matches when the caller had nocasematch on" 'glob_match_nocase "SRC/Auth/X.ts" "src/auth/**"'
check "nocase leaves nocasematch on after a match" '[ "$(nocase_state)" = on ]'
check "nocase misses when the caller had nocasematch on" '! glob_match_nocase "docs/readme.md" "src/auth/**"'
check "nocase leaves nocasematch on after a miss" '[ "$(nocase_state)" = on ]'
shopt -u nocasematch

check "any_glob_nocase matches on a later glob" 'any_glob_nocase "SRC/Auth/X.ts" "lib/**" "src/auth/**"'
check "any_glob_nocase leaves nocasematch off after a match" '[ "$(nocase_state)" = off ]'
check "any_glob_nocase misses with no matching glob" '! any_glob_nocase "SRC/Auth/X.ts" "lib/**" "docs/**"'
check "any_glob_nocase leaves nocasematch off after a miss" '[ "$(nocase_state)" = off ]'
check "any_glob (case-sensitive) is unaffected by a prior nocase call" '! any_glob "SRC/Auth/X.ts" "src/auth/**"'

exit "$fail"
