#!/bin/bash
# shellcheck disable=SC2016 # jq programs: the dollar variables belong to jq

TEAM_EXIT_FENCE_COLLISION=4

_TEAM_CFG_REQUIRED='["owners","allow_repos","label_actors","engine_repo"]'

_TEAM_CFG_DEFAULTS='{"deny_repos":[],"concurrency":1,"scheduler":"auto","dispatch_every_minutes":10,"librarian_at":"02:30","context_window_tokens":200000,"handoff_ratio":0.6,"max_run_minutes":90,"eng_allowed_tools":[],"memory_index":"","daily_log":"","reindex_command":"","stale_after_days":90}'

_TEAM_CFG_CHECKS='
def strs: type == "array" and all(.[]; type == "string");
def names: strs and length > 0 and all(.[]; test("^\\S+$"));
def posint: type == "number" and . == floor and . >= 1;
def repore: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$";
def globre: "^[A-Za-z0-9._-]+/([A-Za-z0-9._-]+|\\*)$";
def globs: strs and all(.[]; test(globre));
def bad($k; ok; $why): select(has($k) and (.[$k] | ok | not)) | "\($k) \($why)";
(($defaults | keys) + $required) as $known
| if type != "object" then "top level must be a JSON object" else (
    (keys_unsorted[] | select(. as $k | $known | any(.[]; . == $k) | not) | "unknown key \"\(.)\""),
    ($required[] as $k | select(has($k) | not) | "\($k) is required"),
    bad("owners"; names; "must be a non-empty array of strings without whitespace"),
    bad("label_actors"; names; "must be a non-empty array of strings without whitespace"),
    bad("allow_repos"; globs and length > 0; "must be a non-empty array of owner/repo or owner/* entries"),
    bad("deny_repos"; globs; "must be an array of owner/repo or owner/* entries"),
    bad("engine_repo"; type == "string" and test(repore); "must be a string of the form owner/repo"),
    bad("concurrency"; posint; "must be an integer of at least 1"),
    bad("dispatch_every_minutes"; posint; "must be an integer of at least 1"),
    bad("context_window_tokens"; posint; "must be an integer of at least 1"),
    bad("max_run_minutes"; posint; "must be an integer of at least 1"),
    bad("stale_after_days"; posint; "must be an integer of at least 1"),
    bad("handoff_ratio"; type == "number" and . > 0 and . <= 1; "must be a number above 0 and at most 1"),
    bad("scheduler"; . as $s | ["auto","systemd","launchd","cron"] | any(.[]; . == $s); "must be one of auto, systemd, launchd, cron"),
    bad("librarian_at"; type == "string" and test("^([01][0-9]|2[0-3]):[0-5][0-9]$"); "must be a HH:MM time"),
    bad("eng_allowed_tools"; strs and all(.[]; length > 0); "must be an array of non-empty strings"),
    bad("memory_index"; type == "string"; "must be a string"),
    bad("daily_log"; type == "string"; "must be a string"),
    bad("reindex_command"; type == "string"; "must be a string")
  ) end
'

_TEAM_ALLOWED_CHECK='
($repo | ascii_downcase) as $r
| def hit($e):
    ($e | ascii_downcase) as $e
    | if ($e | endswith("/*")) then ($r | split("/")[0]) == ($e | split("/")[0]) else $r == $e end;
  (any(.allow_repos[]; hit(.)))
  and ((.engine_repo | ascii_downcase) != $r)
  and ((any(.deny_repos[]; hit(.))) | not)
  and (($cfgrepo == "") or ($cfgrepo != $r))
'

_team_need_cfg() {
  [ -n "${TEAM_CFG:-}" ] && return 0
  echo "team: config: not loaded (call team_config_load first)" >&2
  return 2
}

_team_config_dir() {
  printf '%s\n' "${TEAM_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team}"
}

team_config_load() {
  local dir file err rc=0 line problems
  unset TEAM_CFG
  dir="$(_team_config_dir)" || return 1
  TEAM_CONFIG_DIR="$dir"
  export TEAM_CONFIG_DIR
  file="$dir/config.json"
  if [ ! -f "$file" ]; then
    echo "team: config: $file not found; copy examples/team/ from the do-no-work checkout to $dir" >&2
    return 2
  fi
  err="$(jq -e type "$file" 2>&1 >/dev/null)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    [ "$rc" -ne 4 ] || err="no JSON value in file"
    echo "team: config: invalid JSON in $file: $err" >&2
    return 2
  fi
  problems="$(jq -r --argjson defaults "$_TEAM_CFG_DEFAULTS" --argjson required "$_TEAM_CFG_REQUIRED" "$_TEAM_CFG_CHECKS" "$file")" || return 1
  if [ -n "$problems" ]; then
    while IFS= read -r line; do
      echo "team: config: $line" >&2
    done <<<"$problems"
    return 2
  fi
  TEAM_CFG="$(jq -c --argjson defaults "$_TEAM_CFG_DEFAULTS" '$defaults + .' "$file")" || return 1
  export TEAM_CFG
}

team_cfg() {
  local path="${1:-}"
  _team_need_cfg || return 2
  jq -r --arg p "$path" "($path) | if . == null then error(\"no value at \" + \$p) else . end" <<<"$TEAM_CFG" || {
    echo "team: config: cannot read $path" >&2
    return 1
  }
}

_team_config_repo() {
  local dir out url slug
  dir="${TEAM_CONFIG_DIR:-}"
  out="$(LC_ALL=C git -C "$dir" rev-parse --git-dir 2>&1)" || {
    case "$out" in *"not a git repository"*) return 0 ;; esac
    echo "team: cannot inspect $dir: $out" >&2
    return 1
  }
  out="$(LC_ALL=C git -C "$dir" remote get-url origin 2>&1)" || {
    case "$out" in *"No such remote"*) return 0 ;; esac
    echo "team: cannot read origin of $dir: $out" >&2
    return 1
  }
  url="${out%/}"
  slug="$(printf '%s\n' "$url" | sed -nE 's#^((https?|ssh|git)://([^@/]+@)?|[^@/:]+@)github\.com[:/]+([^/]+/[^/]+)$#\4#p')"
  slug="${slug%.git}"
  printf '%s\n' "$slug" | tr '[:upper:]' '[:lower:]'
}

team_repo_allowed() {
  local repo="${1:-}" cfgrepo rc=0
  _team_need_cfg || return 2
  case "$repo" in
    */*/* | /* | */ | *[[:space:]]*) repo="" ;;
    */*) ;;
    *) repo="" ;;
  esac
  if [ -z "$repo" ]; then
    echo "team: repo must be owner/repo, got '${1:-}'" >&2
    return 2
  fi
  cfgrepo="$(_team_config_repo)" || return 2
  jq -e --arg repo "$repo" --arg cfgrepo "$cfgrepo" "$_TEAM_ALLOWED_CHECK" <<<"$TEAM_CFG" >/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    1) return 1 ;;
  esac
  echo "team: repo allow check failed for $repo (jq exit $rc)" >&2
  return 2
}

team_state_path() {
  printf '%s\n' "${TEAM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/team}"
}

team_state_dir() {
  local dir err
  dir="$(team_state_path)" || return 1
  err="$(mkdir -p "$dir" 2>&1)" || {
    echo "team: cannot create state dir $dir: $err" >&2
    return 1
  }
  printf '%s\n' "$dir"
}

team_key() {
  local repo="${1:-}" n="${2:-}"
  if ! printf '%s' "$repo" | grep -Eq '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'; then
    echo "team: key: repo must be owner/repo, got '$repo'" >&2
    return 1
  fi
  if ! printf '%s' "$n" | grep -Eq '^[0-9]+$'; then
    echo "team: key: issue number must be digits, got '$n'" >&2
    return 1
  fi
  printf '%s__%s__%s\n' "${repo%%/*}" "${repo#*/}" "$n"
}

_team_lock_claim() {
  printf '%s\n' "$$" >"$1/pid" || {
    echo "team: cannot record pid in lock $1" >&2
    return 1
  }
}

_team_lock_live() {
  local pid
  pid="$(cat "$1/pid" 2>/dev/null || true)"
  case "$pid" in '' | *[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null
}

_team_lock_old() {
  [ -n "$(find "$1" -maxdepth 0 -mmin "+$2")" ]
}

team_lock_acquire() {
  local lock max err
  _team_need_cfg || return 2
  max="$(team_cfg .max_run_minutes)" || return 2
  lock="$(team_state_dir)/lock" || return 1
  if err="$(mkdir "$lock" 2>&1)"; then
    _team_lock_claim "$lock"
    return
  fi
  if [ ! -d "$lock" ]; then
    echo "team: cannot create lock $lock: $err" >&2
    return 1
  fi
  if _team_lock_live "$lock" || ! _team_lock_old "$lock" "$max"; then
    echo "team: lock held ($lock)" >&2
    return 1
  fi
  rm -rf "$lock" || return 1
  if ! err="$(mkdir "$lock" 2>&1)"; then
    echo "team: lock held (taken by another tick: $err)" >&2
    return 1
  fi
  _team_lock_claim "$lock"
}

team_lock_release() {
  local lock pid
  lock="$(team_state_dir)/lock" || return 1
  [ -d "$lock" ] || return 0
  pid="$(cat "$lock/pid" 2>/dev/null || true)"
  if [ "$pid" != "$$" ]; then
    echo "team: lock not held by this process ($lock)" >&2
    return 1
  fi
  rm -rf "$lock"
}

team_fence() {
  local hex
  if [ -n "${TEAM_FENCE:-}" ]; then
    printf '%s\n' "$TEAM_FENCE"
    return 0
  fi
  hex="$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')" || return 1
  if [ "${#hex}" -ne 16 ]; then
    echo "team: fence: could not read /dev/urandom" >&2
    return 1
  fi
  printf 'TEAMDATA-%s\n' "$hex"
}

team_fenced_file() {
  local src="${1:-}" dst="${2:-}" fence="${3:-}" rc=0 tmp
  if [ -z "$src" ] || [ -z "$dst" ] || [ -z "$fence" ]; then
    echo "team: fenced_file: usage: team_fenced_file <src> <dst> <fence>" >&2
    return 1
  fi
  if [ ! -f "$src" ]; then
    echo "team: fenced_file: cannot read $src" >&2
    return 1
  fi
  grep -qF -- "$fence" "$src" || rc=$?
  case "$rc" in
    0)
      echo "team: fence collision: $src contains the fence token" >&2
      return "$TEAM_EXIT_FENCE_COLLISION"
      ;;
    1) ;;
    *)
      echo "team: fenced_file: grep failed on $src (exit $rc)" >&2
      return 1
      ;;
  esac
  tmp="$dst.tmp.$$"
  {
    printf '<<<%s\n' "$fence"
    cat -- "$src"
    [ -z "$(tail -c 1 "$src")" ] || printf '\n'
    printf '%s>>>\n' "$fence"
  } >"$tmp" || {
    rm -f "$tmp"
    echo "team: fenced_file: cannot write $dst" >&2
    return 1
  }
  mv "$tmp" "$dst"
}

_team_record_write() {
  local file="$1" tmp="$2" filter="$3"
  shift 3
  if [ -f "$file" ]; then
    jq -c "$@" "$filter" "$file" >"$tmp" 2>&1 || return 1
  else
    printf '{}\n' | jq -c "$@" "$filter" >"$tmp" 2>&1 || return 1
  fi
  jq -se 'length == 1 and (.[0] | type == "object")' "$tmp" >/dev/null 2>&1
}

team_record() {
  local key="${1:-}" filter="${2:-}" dir file tmp
  shift 2 || {
    echo "team: record: usage: team_record <key> <jq-filter> [jq args]" >&2
    return 1
  }
  if ! printf '%s' "$key" | grep -Eq '^[A-Za-z0-9_][A-Za-z0-9._-]*$'; then
    echo "team: record: invalid key '$key'" >&2
    return 1
  fi
  dir="$(team_state_dir)/runs" || return 1
  mkdir -p "$dir" || return 1
  file="$dir/$key.json"
  tmp="$file.tmp.$$"
  if ! _team_record_write "$file" "$tmp" "$filter" "$@"; then
    echo "team: record: cannot update $key: $(cat "$tmp" 2>/dev/null)" >&2
    rm -f "$tmp"
    return 1
  fi
  mv "$tmp" "$file"
}

team_log() {
  printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

team_expand_path() {
  local tilde='~'
  case "${1:-}" in
    "$tilde") printf '%s\n' "$HOME" ;;
    "$tilde"/*) printf '%s\n' "$HOME/${1#??}" ;;
    *) printf '%s\n' "${1:-}" ;;
  esac
}

team_today() {
  local day="${TEAM_TODAY:-}"
  if [ -z "$day" ]; then
    date +%Y-%m-%d
    return
  fi
  case "$day" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) printf '%s\n' "$day" ;;
    *)
      echo "team: TEAM_TODAY must be YYYY-MM-DD, got '$day'" >&2
      return 1
      ;;
  esac
}
