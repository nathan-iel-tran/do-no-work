#!/bin/bash
set -uo pipefail
export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"

MAX_LINES=40
LIMIT="${CLAUDE_STOP_GATE_TIMEOUT:-300}"
EDIT_LIMIT="${CLAUDE_STOP_TYPECHECK_TIMEOUT:-90}"

WATCHDOG='
my $limit = shift;
my $pid = fork();
die "fork: $!" unless defined $pid;
if (!$pid) { setpgrp(0, 0); exec @ARGV or exit 127; }
setpgrp($pid, $pid);
$SIG{ALRM} = sub { kill "TERM", -$pid; sleep 1; kill "KILL", -$pid; waitpid($pid, 0); exit 124; };
alarm $limit;
waitpid($pid, 0);
my $st = $?;
exit($st & 127 ? 128 + ($st & 127) : $st >> 8);
'

run_timed() {
  local limit="$1"
  shift
  if command -v perl >/dev/null; then perl -e "$WATCHDOG" "$limit" "$@"
  elif command -v gtimeout >/dev/null; then gtimeout "$limit" "$@"
  elif [ -n "$(type -P timeout)" ]; then command timeout "$limit" "$@"
  else "$@"
  fi
}

detect_cmd() {
  local parts=()
  if [ -f go.mod ]; then
    parts+=("go vet ./... && go test ./...")
  elif [ -f package.json ] && jq -e '.scripts.test' package.json >/dev/null 2>&1; then
    parts+=("npm test --silent")
  elif [ -f uv.lock ] && grep -qs pytest pyproject.toml && command -v uv >/dev/null; then
    parts+=("uv run --frozen pytest -q -x")
  elif [ -f pytest.ini ] || grep -qs pytest pyproject.toml; then
    parts+=("python3 -m pytest -q -x")
  fi
  if [ -f openspec/config.yaml ] && command -v openspec >/dev/null; then
    parts+=("openspec validate --strict --all")
  fi
  local out="" p
  for p in "${parts[@]+"${parts[@]}"}"; do out="${out:+$out && }$p"; done
  printf '%s' "$out"
}

trusted_repo() {
  local url owner
  url=$(git remote get-url origin 2>/dev/null) || return 1
  for owner in ${CLAUDE_STOP_GATE_OWNERS:-}; do
    case "$url" in *github.com[:/]"$owner"/*) return 0 ;; esac
  done
  return 1
}

select_cmd() {
  if [ -n "${CLAUDE_STOP_GATE_CMD:-}" ]; then printf '%s' "$CLAUDE_STOP_GATE_CMD"; return; fi
  trusted_repo || return 0
  if [ -s .claude/stop-gate ]; then head -n 1 .claude/stop-gate; return; fi
  detect_cmd
}

tree_fingerprint() {
  {
    printf '%s\n' "$1"
    git rev-parse HEAD 2>/dev/null
    git diff HEAD 2>/dev/null
    git ls-files --others --exclude-standard 2>/dev/null | while IFS= read -r f; do
      printf '%s ' "$f"
      cksum < "$f" 2>/dev/null
    done
  } | cksum
}

gate_fail() {
  local label="$1" rc="$2" out="$3" limit="$4" sum clipped
  sum=$(printf '%s' "$out" | cksum)
  if [ "$ACTIVE" = true ] && [ "$(cat "$STATE" 2>/dev/null)" = "$sum" ]; then
    echo "{\"systemMessage\":\"stop-gate: same failure after a retry, allowing stop\"}"
    exit 0
  fi
  printf '%s' "$sum" > "$STATE"
  clipped=$(awk -v n="$MAX_LINES" 'NR <= n' <<<"$out")
  [ "$rc" -eq 124 ] && clipped="timed out after ${limit}s
$clipped"
  block "stop-gate: $label failed (exit $rc). Fix before finishing.
$clipped"
  exit 0
}

block() {
  jq -n --arg r "$1" '{decision:"block",reason:$r}'
}

root_entries() {
  awk -v r="$ROOT/" 'index($0, r) == 1 { found = 1 } END { exit !found }' "$ACC"
}

drop_root_entries() {
  local keep
  [ -f "$ACC" ] && [ ! -L "$ACC" ] || return 0
  keep=$(awk -v r="$ROOT/" 'index($0, r) != 1' "$ACC")
  printf '%s' "$keep" > "$ACC"
  [ -z "$keep" ] || printf '\n' >> "$ACC"
}

edited_list() {
  trusted_repo && [ -f "$ACC" ] && [ ! -L "$ACC" ] && root_entries && printf '%s' "$ACC"
}

run_cmd_check() {
  local fingerprint out rc
  fingerprint=$(tree_fingerprint "$CMD")
  [ "$(cat "$GREEN" 2>/dev/null)" = "$fingerprint" ] && return 0
  rc=0
  out=$(run_timed "$LIMIT" bash -c "$CMD" 2>&1) || rc=$?
  [ "$rc" -eq 0 ] || gate_fail "\`$CMD\`" "$rc" "$out" "$LIMIT"
  printf '%s' "$fingerprint" > "$GREEN"
}

run_edited_check() {
  local out rc=0
  NOTES=$(mktemp)
  trap 'rm -f "$NOTES"' EXIT
  out=$(run_timed "$EDIT_LIMIT" bash "$(dirname "$0")/stop-typecheck.sh" "$ROOT" "$EDITED" 2>"$NOTES") || rc=$?
  cat "$NOTES" >&2
  [ "$rc" -eq 0 ] || gate_fail "type/lint check of edited files" "$rc" "$out" "$EDIT_LIMIT"
}

baseline_path() {
  local sum
  sum=$(printf '%s' "$1" | cksum)
  printf '%s.base.%s' "$STATE" "${sum%% *}"
}

baseline_dir() {
  local dir
  dir=$(dirname "$FILE_PATH")
  while [ "$dir" != / ] && [ "$dir" != . ] && [ ! -d "$dir" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir" ] && [ "$dir" != . ] && { printf '%s' "$dir"; return; }
  printf '%s' "$CWD"
}

record_baseline() {
  local dir root file
  dir=$(baseline_dir)
  [ -n "$dir" ] || exit 0
  root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
  file=$(baseline_path "$root")
  [ -e "$file" ] && exit 0
  cd "$root" || exit 0
  tree_fingerprint "" > "$file"
  exit 0
}

baseline_fields() {
  printf '%s' "$INPUT" | jq -nj '
    [inputs] | if length == 1 and (.[0] | type) == "object" then .[0] else error("shape") end
    | (.session_id // "none") as $s | (.cwd // "") as $c | (.tool_input // {}) as $t
    | if ($s | type) == "string" and ($c | type) == "string" and ($t | type) == "object" and (($t.file_path // "") | type) == "string"
      then ($s | gsub("\u0000"; "_")), "\u0000", ($c | gsub("\u0000"; "")), "\u0000", ($t.file_path // "" | gsub("\u0000"; "")), "\u0000"
      else error("shape") end' 2>/dev/null
}

parse_full() {
  CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
  ACTIVE=$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false')
  SESSION=$(printf '%s' "$INPUT" | jq -r '.session_id // "none"' | tr -c 'A-Za-z0-9_-' '_')
}

INPUT=$(cat)
if [ "${1:-}" = --baseline ]; then
  if { IFS= read -r -d '' SESSION && IFS= read -r -d '' CWD && IFS= read -r -d '' FILE_PATH; } < <(baseline_fields); then
    case $SESSION in
      *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-]*) SESSION=$(printf '%s\n' "$SESSION" | tr -c 'A-Za-z0-9_-' '_') ;;
      *) SESSION="${SESSION}_" ;;
    esac
    CWD=${CWD%"${CWD##*[!$'\n']}"}
    FILE_PATH=${FILE_PATH%"${FILE_PATH##*[!$'\n']}"}
  else
    parse_full
    FILE_PATH=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty')
  fi
else
  parse_full
fi

STATE="${TMPDIR:-/tmp}/claude-stop-gate-$SESSION"
[ "${1:-}" = --baseline ] && record_baseline
ACC="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}/claude-$(id -u)}/claude-edited-$SESSION"

[ -n "$CWD" ] && { cd "$CWD" || exit 0; }
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$ROOT" || exit 0
if [ -z "$(git status --porcelain)" ]; then
  drop_root_entries
  exit 0
fi

CMD=$(select_cmd)
EDITED=$(edited_list)
[ -n "$CMD" ] || [ -n "$EDITED" ] || exit 0

BASELINE=$(baseline_path "$ROOT")
[ -f "$BASELINE" ] && [ "$(cat "$BASELINE")" = "$(tree_fingerprint "")" ] && exit 0

GREEN="$STATE.green"
[ -n "$CMD" ] && run_cmd_check
[ -n "$EDITED" ] && run_edited_check
[ -e "$STATE" ] && : > "$STATE"
drop_root_entries
[ -s "${NOTES:-}" ] && jq -n --rawfile n "$NOTES" '{systemMessage:$n}'
exit 0
