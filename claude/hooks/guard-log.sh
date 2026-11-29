#!/bin/bash
_GUARD_LOG_WARNED=0

_guard_log_warn() {
  [ "$_GUARD_LOG_WARNED" = 1 ] && return 0
  _GUARD_LOG_WARNED=1
  printf 'guard-log: %s\n' "$1" >&2
}

_guard_log_ts() {
  if [ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 2 ]; }; then
    TZ=UTC printf -v "$1" '%(%Y-%m-%dT%H:%M:%SZ)T' -1
  else
    printf -v "$1" '%s' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  fi
}

_guard_log_sha() {
  local out
  if command -v sha256sum >/dev/null 2>&1; then
    out=$(printf '%s' "$2" | sha256sum)
  else
    out=$(printf '%s' "$2" | shasum -a 256)
  fi
  printf -v "$1" '%s' "${out:0:12}"
}

guard_log() {
  local hook=$1 rule=$2 decision=$3 cmd=${4-} cwd=${5-}
  local log=${CLAUDE_GUARD_LOG:-${HOME:+$HOME/.claude/guard-log.jsonl}} dir ts sha repo
  case $log in /*) ;; *) _guard_log_warn "no absolute log path (set HOME or CLAUDE_GUARD_LOG), entry not written"; return 0 ;; esac
  _guard_log_ts ts
  _guard_log_sha sha "$cmd"
  [ "${#sha}" = 12 ] || { _guard_log_warn "no sha256 tool, entry not written"; return 0; }
  cwd=${cwd%/}
  repo=${cwd##*/}
  repo=${repo//[^A-Za-z0-9._-]/_}
  dir=${log%/*}
  dir=${dir:-/}
  [ -d "$dir" ] || mkdir -p "$dir" 2>/dev/null
  { printf '{"ts":"%s","hook":"%s","rule":"%s","decision":"%s","cmd_sha":"%s","cwd_repo":"%s"}\n' \
      "$ts" "$hook" "$rule" "$decision" "$sha" "$repo" >>"$log"; } 2>/dev/null \
    || _guard_log_warn "cannot write $log, decision unchanged"
  return 0
}
