#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/bin/team-miner"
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

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

eval "$(sed -n '/^sha12() {/p;/^sha12_lines() {/,/^}/p' "$BIN")"

per_key_loop() {
  local k
  while IFS= read -r k; do
    sha12 "$k"
  done
}

KEYS="$TMP/keys.txt"
printf '%s\n' 'plain' 'two words' ' lead' 'trail ' 'back\slash' 'cr' 'unicode é' '' 'dup' 'dup' >"$KEYS"
printf 'with\rcr\n' >>"$KEYS"

batched_matches_per_key_loop() { [ "$(sha12_lines <"$KEYS")" = "$(per_key_loop <"$KEYS")" ]; }
known_key_is_sha256_prefix() { [ "$(printf 'abc\n' | sha12_lines)" = "ba7816bf8f01" ]; }
order_and_count_preserved() {
  [ "$(sha12_lines <"$KEYS" | wc -l | tr -d ' ')" = "$(wc -l <"$KEYS" | tr -d ' ')" ] &&
    [ "$(sha12_lines <"$KEYS" | sed -n '1p')" = "$(sha12 plain)" ] &&
    [ "$(sha12_lines <"$KEYS" | sed -n '11p')" = "$(sha12 "$(printf 'with\rcr')")" ]
}
empty_list_gives_no_output() { [ -z "$(sha12_lines </dev/null)" ]; }

without_digest_sha_uses_per_key_loop() {
  mkdir -p "$TMP/fakeperl"
  printf '#!/bin/bash\nexit 2\n' >"$TMP/fakeperl/perl"
  chmod +x "$TMP/fakeperl/perl"
  [ "$(PATH="$TMP/fakeperl:$PATH" sha12_lines <"$KEYS")" = "$(per_key_loop <"$KEYS")" ]
}
utf8_env_does_not_break_hashing() {
  [ "$(PERL_UNICODE=SD sha12_lines <"$KEYS")" = "$(per_key_loop <"$KEYS")" ]
}

check "batched iids equal the per-key sha256 loop" batched_matches_per_key_loop
check "iid of a known key is its sha256 prefix" known_key_is_sha256_prefix
check "order and count are preserved" order_and_count_preserved
check "empty list gives no output" empty_list_gives_no_output
check "missing Digest::SHA falls back to the per-key loop" without_digest_sha_uses_per_key_loop
check "PERL_UNICODE does not break hashing" utf8_env_does_not_break_hashing
check "merge_candidates hashes in one pass" bash -c '! grep -q "sha12 \"\$k\" >>" "$1"' _ "$BIN"

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
