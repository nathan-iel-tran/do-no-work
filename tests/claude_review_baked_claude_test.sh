#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/scripts/claude-review-baked-claude.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0

eq() {
  if [ "$3" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (expected: $2, got: $3)"
    fail=1
  fi
}
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

sha_of() {
  if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1; else shasum -a 256 < "$1" | cut -d' ' -f1; fi
}

mkdir -p "$work/bin" "$work/action/src/entrypoints" "$work/baked/2.1.332"
stub_install "$work/bin" uname <<'SH'
#!/bin/bash
case "$1" in
  -s) echo "${FAKE_OS:-Linux}" ;;
  -m) echo "${FAKE_ARCH:-x86_64}" ;;
esac
SH
stub_install "$work/bin" curl <<'SH'
#!/bin/bash
printf '%s\n' "$*" >> "$FAKE_CURL_LOG"
[ "${FAKE_CURL_FAIL:-0}" = 1 ] && exit 22
cat "$FAKE_MANIFEST"
SH

printf '#!/bin/bash\necho 2.1.332\n' > "$work/baked/2.1.332/claude"
chmod +x "$work/baked/2.1.332/claude"
GOOD=$(sha_of "$work/baked/2.1.332/claude")

action_pins() {
  printf 'async function installClaudeCode() {\n  const claudeCodeVersion = "%s";\n}\n' "$1" > "$work/action/src/entrypoints/run.ts"
}
manifest() {
  printf '{"version":"2.1.332","platforms":{"darwin-arm64":{"checksum":"%s"},"linux-x64":{"checksum":"%s","size":1}}}\n' \
    "$(printf 'a%.0s' $(seq 64))" "$1" > "$work/manifest.json"
}

run() {
  : > "$work/out.gh"
  : > "$work/curl.log"
  env PATH="$work/bin:$PATH" ACTION_DIR="$work/action" BAKED_ROOT="$work/baked" GITHUB_OUTPUT="$work/out.gh" \
    FAKE_MANIFEST="$work/manifest.json" FAKE_CURL_LOG="$work/curl.log" CLAUDE_RELEASES_URL="https://releases.example" \
    "$@" bash "$SCRIPT" > "$work/out" 2>&1
  RC=$?
  OUT=$(cat "$work/out.gh")
}

action_pins 2.1.332
manifest "$GOOD"
run
eq "match: exit 0" 0 "$RC"
eq "match: path is the baked binary" "path=$work/baked/2.1.332/claude" "$OUT"
eq "match: fetches the manifest of the pinned version" "-fsSL --max-time 20 --retry 2 https://releases.example/2.1.332/manifest.json" "$(cat "$work/curl.log")"

action_pins 2.1.400
run
eq "newer pin: exit 0" 0 "$RC"
eq "newer pin: empty path" "path=" "$OUT"
check "newer pin: notice names the missing build" "grep -q 'no baked build at $work/baked/2.1.400/claude' '$work/out'"
check "newer pin: no manifest fetch" "[ ! -s '$work/curl.log' ]"
action_pins 2.1.332

run FAKE_ARCH=aarch64
eq "arm64 runner: empty path" "path=" "$OUT"
run FAKE_OS=Darwin FAKE_ARCH=arm64
eq "macOS runner: empty path" "path=" "$OUT"

rm "$work/action/src/entrypoints/run.ts"
run
eq "no action source: exit 0" 0 "$RC"
eq "no action source: empty path" "path=" "$OUT"
printf 'const other = "1";\n' > "$work/action/src/entrypoints/run.ts"
run
eq "no version in action source: empty path" "path=" "$OUT"
printf 'const claudeCodeVersion = "latest";\n' > "$work/action/src/entrypoints/run.ts"
run
eq "non-numeric version: empty path" "path=" "$OUT"
action_pins 2.1.332

chmod -x "$work/baked/2.1.332/claude"
run
eq "binary not executable: empty path" "path=" "$OUT"
chmod +x "$work/baked/2.1.332/claude"

run FAKE_CURL_FAIL=1
eq "manifest unreachable: exit 0" 0 "$RC"
eq "manifest unreachable: empty path" "path=" "$OUT"

printf '{"platforms":{"darwin-arm64":{"checksum":"%s"}}}\n' "$GOOD" > "$work/manifest.json"
run
eq "manifest without linux-x64: empty path" "path=" "$OUT"
printf 'not json' > "$work/manifest.json"
run
eq "manifest not json: empty path" "path=" "$OUT"
manifest "abc"
run
eq "short checksum: empty path" "path=" "$OUT"
manifest "$(printf 'a%.0s' $(seq 63))Z"
run
eq "non-hex checksum: empty path" "path=" "$OUT"
mv "$work/baked/2.1.332/claude" "$work/claude.moved"
manifest "$GOOD"
run
eq "missing binary: empty path" "path=" "$OUT"
mv "$work/claude.moved" "$work/baked/2.1.332/claude"

manifest "$(printf 'b%.0s' $(seq 64))"
run
eq "checksum mismatch: exit 1" 1 "$RC"
eq "checksum mismatch: no path" "" "$OUT"
check "checksum mismatch: error names the binary" "grep -q '::error::$work/baked/2.1.332/claude has sha256 $GOOD' '$work/out'"

manifest "$GOOD"
env -u ACTION_DIR bash "$SCRIPT" > "$work/out" 2>&1
eq "no ACTION_DIR: exit 1" 1 "$?"
bash "$SCRIPT" --help > "$work/out" 2>&1
eq "help: exit 0" 0 "$?"

exit "$fail"
