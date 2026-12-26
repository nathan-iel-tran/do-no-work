#!/bin/bash
set -uo pipefail

case "${1:-}" in
  -h | --help)
    cat <<'USAGE'
Usage: claude-review-baked-claude.sh
Finds a Claude Code build baked into a self-hosted runner image at
<BAKED_ROOT>/<version>/claude, for the exact version the claude-code-action in ACTION_DIR installs
(its src/entrypoints/run.ts). Appends path=<binary> to GITHUB_OUTPUT when the runner is linux-x64,
the binary exists and its sha256 equals the linux-x64 checksum in that version's release manifest;
otherwise path= (empty), and the action installs Claude Code itself. A checksum mismatch is an
error (exit 1): the baked binary was changed after the image was built.
Env: ACTION_DIR (required), BAKED_ROOT (default /opt/claude-code),
     CLAUDE_RELEASES_URL (default https://downloads.claude.ai/claude-code-releases).
USAGE
    exit 0
    ;;
esac

: "${ACTION_DIR:?ACTION_DIR must name the claude-code-action directory}"
root="${BAKED_ROOT:-/opt/claude-code}"
releases="${CLAUDE_RELEASES_URL:-https://downloads.claude.ai/claude-code-releases}"
out="${GITHUB_OUTPUT:-/dev/stdout}"

use() {
  printf 'path=%s\n' "$1" >> "$out"
  exit 0
}

skip() {
  echo "::notice::Claude Code is installed by the action: $1"
  use ""
}

[ "$(uname -s) $(uname -m)" = "Linux x86_64" ] || skip "runner is not linux-x64"

run_ts="$ACTION_DIR/src/entrypoints/run.ts"
[ -f "$run_ts" ] || skip "$run_ts not found"
version=$(sed -n 's/^ *const claudeCodeVersion = "\([0-9][0-9.]*\)";.*/\1/p' "$run_ts" | head -n 1)
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) skip "no Claude Code version found in $run_ts" ;;
esac

bin="$root/$version/claude"
[ -f "$bin" ] && [ -x "$bin" ] || skip "no baked build at $bin"

if ! manifest=$(curl -fsSL --max-time 20 --retry 2 "$releases/$version/manifest.json"); then
  skip "the $version release manifest could not be fetched"
fi
want=$(jq -r '.platforms["linux-x64"].checksum // empty' <<< "$manifest" 2>/dev/null)
case "$want" in
  [0-9a-f]*) [ "${#want}" -eq 64 ] || skip "the $version manifest has no linux-x64 sha256" ;;
  *) skip "the $version manifest has no linux-x64 sha256" ;;
esac

if command -v sha256sum > /dev/null; then
  have=$(sha256sum "$bin" | cut -d' ' -f1)
else
  have=$(shasum -a 256 "$bin" | cut -d' ' -f1)
fi
if [ "$have" != "$want" ]; then
  echo "::error::$bin has sha256 $have, the $version release manifest says $want"
  exit 1
fi

echo "Using the baked Claude Code $version at $bin (sha256 matches the release manifest)"
use "$bin"
