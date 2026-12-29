#!/bin/bash

RE_HOME="${REVIEW_EVAL_HOME:-$HOME/.cache/review-eval}"
GH="${GH:-gh}"
CLAUDE="${CLAUDE:-claude}"

die() {
  echo "review-eval: $1" >&2
  exit "${2:-1}"
}

log() { echo "review-eval: $*" >&2; }

need_cmds() {
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || die "missing required command: $c" 2
  done
}

now_epoch() { echo "${REVIEW_EVAL_NOW:-$(date +%s)}"; }

hash256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi
}

stable_rank() { printf '%s' "$1" | cksum | cut -d' ' -f1; }

repo_key() { printf '%s' "$1" | sed 's#/#__#g'; }

file_age_seconds() {
  local m
  m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1")
  echo $(($(now_epoch) - m))
}

require_int() {
  case "$2" in
    '' | *[!0-9]*) die "$1 needs a non-negative integer, got '$2'" 2 ;;
  esac
}

size_bucket() {
  local n=$1
  if [ "$n" -lt 100 ]; then echo '<100'
  elif [ "$n" -lt 300 ]; then echo '100-299'
  elif [ "$n" -lt 1000 ]; then echo '300-999'
  else echo '1000+'
  fi
}

json_file_ok() { jq -e . "$1" >/dev/null 2>&1; }

atomic_write() {
  local dest=$1 tmp
  tmp="$dest.tmp.$$"
  cat > "$tmp"
  mv "$tmp" "$dest"
}

run_with_timeout() {
  local secs=$1 flag=$2 pid wd rc
  shift 2
  "$@" &
  pid=$!
  (
    waited=0
    while [ "$waited" -lt "$secs" ] && kill -0 "$pid" 2>/dev/null; do
      sleep 1
      waited=$((waited + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
      : > "$flag"
      kill -TERM "$pid" 2>/dev/null
      sleep 2
      kill -KILL "$pid" 2>/dev/null
    fi
    exit 0
  ) > /dev/null 2>&1 &
  wd=$!
  rc=0
  wait "$pid" || rc=$?
  kill "$wd" 2>/dev/null || true
  wait "$wd" 2>/dev/null || true
  return "$rc"
}

gh_quota_guard() {
  local rl remaining reset wait max
  [ "${RE_QUOTA_CHECKED:-}" = 1 ] && return 0
  RE_QUOTA_CHECKED=1
  if ! rl=$("$GH" api rate_limit 2>/dev/null); then
    log "warning: could not read the GitHub rate limit; continuing"
    return 0
  fi
  read -r remaining reset < <(printf '%s' "$rl" | jq -r '[.resources.core, .resources.graphql] | min_by(.remaining) | "\(.remaining) \(.reset)"')
  [ "$remaining" -ge "${REVIEW_EVAL_MIN_QUOTA:-200}" ] && return 0
  wait=$((reset - $(now_epoch) + 2))
  [ "$wait" -lt 0 ] && wait=0
  max="${REVIEW_EVAL_MAX_WAIT:-900}"
  if [ "$wait" -gt "$max" ]; then
    die "GitHub quota is at $remaining and resets in ${wait}s (limit ${max}s); rerun after the reset" 75
  fi
  log "GitHub quota is at $remaining; waiting ${wait}s for the reset"
  "${REVIEW_EVAL_SLEEP:-sleep}" "$wait"
}

gh_cached() {
  local name=$1 file ttl
  shift
  file="$RE_HOME/cache/gh/$name.json"
  ttl="${REVIEW_EVAL_CACHE_TTL:-43200}"
  mkdir -p "$(dirname "$file")"
  if [ -f "$file" ] && [ "$(file_age_seconds "$file")" -lt "$ttl" ] && json_file_ok "$file"; then
    cat "$file"
    return 0
  fi
  gh_quota_guard
  "$@" | atomic_write "$file" || die "gh call failed: $*"
  json_file_ok "$file" || die "gh returned invalid JSON for: $*"
  cat "$file"
}

resolve_clone() {
  local slug=$1 root d url lower
  root="${REVIEW_EVAL_CLONES:-$HOME/Github}"
  lower=$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]')
  for d in "$root"/*/; do
    [ -d "${d}.git" ] || continue
    url=$(git -C "$d" remote get-url origin 2>/dev/null | tr '[:upper:]' '[:lower:]') || continue
    case "$url" in
      *github.com[:/]"$lower" | *github.com[:/]"$lower".git) echo "${d%/}"; return 0 ;;
    esac
  done
  return 1
}

is_git_dir() { [ -n "${1:-}" ] && { [ -e "$1/.git" ] || [ -d "$1/objects" ]; }; }

eval_jq() {
  local __jq_script
  __jq_script=$(jq "$@") || return
  eval "$__jq_script"
}
