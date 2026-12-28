#!/bin/bash
# shellcheck disable=SC2016 # jq programs: the dollar variables belong to jq
# shellcheck disable=SC2034 # the TEAM_* variables are read by team-dispatch, which sources this file

TEAM_EXIT_FENCE_COLLISION=4
_TEAM_SCOPE_LIMIT=1000

_TEAM_CFG_REQUIRED='["owners","allow_repos","label_actors","engine_repo"]'

_TEAM_CFG_DEFAULTS='{"deny_repos":[],"lesson_authors":null,"concurrency":1,"scheduler":"auto","dispatch_every_minutes":10,"librarian_at":"02:30","miner_at":"03:30","context_window_tokens":200000,"handoff_ratio":0.6,"max_run_minutes":90,"eng_allowed_tools":[],"eng_env":[],"allow_unsandboxed_checks":false,"eng_sandbox_domains":[],"eng_sandbox_allow_read":[],"eng_app_id_command":"cat \"$HOME/.config/do-no-work/engineer-app/app-id\"","eng_app_key_command":"cat \"$HOME/.config/do-no-work/engineer-app/private-key.pem\"","memory_index":"","daily_log":"","reindex_command":"","stale_after_days":90,"team_identity":null,"eng_git_identity":null,"allow_topic":"","chief_answers":true,"reap_on_exit":false,"chief_answer_seconds":300,"librarian_timeout_seconds":1800,"roles":{},"knowledge":{"read_paths":[],"write_paths":[],"staging_file":"","search_mcp":"","after_write":""},"security":{"report_dir":"security","semgrep_rules":"","history_commits":200,"scan_timeout_seconds":300,"model_timeout_seconds":900}}'

_TEAM_CFG_CHECKS='
def strs: type == "array" and all(.[]; type == "string");
def names: strs and length > 0 and all(.[]; test("^\\S+$"));
def posint: type == "number" and . == floor and . >= 1;
def repore: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$";
def globre: "^[A-Za-z0-9._-]+/([A-Za-z0-9._-]+|\\*)$";
def globs: strs and all(.[]; test(globre));
def bad($k; ok; $why): select(has($k) and (.[$k] | ok | not)) | "\($k) \($why)";
def kpaths: type == "array" and all(.[]; type == "string" and test("\\A(/|~/)[^\\n]*[^/\\n][^\\n]*\\z"));
def kbad($k; ok; $why): select(has($k) and (.[$k] | ok | not)) | "knowledge.\($k) \($why)";
def knowledge_problems:
  if type != "object" then "knowledge must be an object" else (
    (keys_unsorted[] | select(. as $k | ["read_paths","write_paths","staging_file","search_mcp","after_write"] | any(.[]; . == $k) | not) | "knowledge.\(.) is not a known key"),
    kbad("read_paths"; kpaths; "must be an array of absolute or ~/ paths, not / or ~/ alone"),
    kbad("write_paths"; kpaths; "must be an array of absolute or ~/ paths, not / or ~/ alone"),
    kbad("staging_file"; type == "string" and (. == "" or test("\\A(/|~/)[^\\n]*[^/\\n][^\\n]*\\.md\\z")); "must be an absolute or ~/ path ending in .md, or empty"),
    kbad("search_mcp"; type == "string" and test("\\A[A-Za-z0-9._-]*\\z"); "must be an MCP server name of letters, digits, dot, underscore and hyphen"),
    kbad("after_write"; type == "string"; "must be a string")
  ) end;
def identity_ok: type == "string" and length > 0 and (test("[\\x00-\\x1f\\x7f<>]") | not) and (test("^\\s|\\s$") | not);
def identity_problems($p):
  if type != "object" then "\($p) must be an object" else (
    (keys_unsorted[] | select(. != "name" and . != "email") | "\($p).\(.) is not a known key"),
    (["name","email"][] as $k | select(has($k) | not) | "\($p).\($k) is required"),
    (select(has("name") and (.name | identity_ok | not)) | "\($p).name must be a non-empty string without control characters, angle brackets or surrounding whitespace"),
    (select(has("email") and (.email | (identity_ok and test("^[^@]+@[^@]+$")) | not)) | "\($p).email must be an address with one @ and no control characters, angle brackets or surrounding whitespace")
  ) end;
def sbad($k; ok; $why): select(has($k) and (.[$k] | ok | not)) | "security.\($k) \($why)";
def security_problems:
  if type != "object" then "security must be an object" else (
    (keys_unsorted[] | select(. as $k | ["report_dir","semgrep_rules","history_commits","scan_timeout_seconds","model_timeout_seconds"] | any(.[]; . == $k) | not) | "security.\(.) is not a known key"),
    sbad("report_dir"; type == "string" and test("^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$") and (split("/") | all(.[]; . != ".." and . != ".")); "must be a relative directory inside the config repo, without .. segments"),
    sbad("semgrep_rules"; type == "string" and (. == "" or test("\\A(/|~/)[^\\n]*[^/\\n][^\\n]*\\z")); "must be an absolute or ~/ path, or empty"),
    sbad("history_commits"; type == "number" and . == floor and . >= 1 and . <= 5000; "must be an integer from 1 to 5000"),
    sbad("scan_timeout_seconds"; type == "number" and . == floor and . >= 1 and . <= 86400; "must be an integer from 1 to 86400"),
    sbad("model_timeout_seconds"; type == "number" and . == floor and . >= 1 and . <= 86400; "must be an integer from 1 to 86400")
  ) end;
(($defaults | keys) + $required) as $known
| if type != "object" then "top level must be a JSON object" else (
    (keys_unsorted[] | select(. as $k | $known | any(.[]; . == $k) | not) | "unknown key \"\(.)\""),
    ($required[] as $k | select(has($k) | not) | "\($k) is required"),
    bad("owners"; names; "must be a non-empty array of strings without whitespace"),
    bad("label_actors"; names; "must be a non-empty array of strings without whitespace"),
    (select(.lesson_authors != null) | bad("lesson_authors"; names; "must be a non-empty array of strings without whitespace")),
    (select(.lesson_authors != null and (.lesson_authors | names)) | bad("lesson_authors"; all(.[]; test("^app/"; "i") | not); "must not hold app/<slug>: gh search reports an App as <slug>[bot]")),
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
    bad("miner_at"; type == "string" and test("^([01][0-9]|2[0-3]):[0-5][0-9]$"); "must be a HH:MM time"),
    bad("eng_allowed_tools"; strs and all(.[]; length > 0); "must be an array of non-empty strings"),
    bad("eng_env"; strs and all(.[]; test("^[A-Za-z_][A-Za-z0-9_]*\\*?$")); "must be an array of environment variable names, each with an optional trailing *"),
    bad("allow_unsandboxed_checks"; type == "boolean"; "must be true or false"),
    bad("eng_sandbox_domains"; strs and all(.[]; test("^(\\*\\.)?[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$")); "must be an array of host names, each with an optional leading *."),
    bad("eng_sandbox_allow_read"; strs and all(.[]; test("^(~/|/)\\S+$")); "must be an array of paths starting with ~/ or /, without whitespace"),
    bad("eng_sandbox_allow_read"; (strs | not) or all(.[]; test("^(~/\\.config/?|~/\\.config/gh(/.*)?)$") | not); "must not grant ~/.config/gh or a directory that holds it"),
    bad("eng_app_id_command"; type == "string" and length > 0; "must be a non-empty command string"),
    bad("eng_app_key_command"; type == "string" and length > 0; "must be a non-empty command string"),
    bad("memory_index"; type == "string"; "must be a string"),
    bad("daily_log"; type == "string"; "must be a string"),
    bad("reindex_command"; type == "string"; "must be a string"),
    bad("allow_topic"; type == "string" and test("^[a-z0-9][a-z0-9-]{0,49}$"); "must be a GitHub topic: lowercase letters, digits and hyphens, starting with a letter or digit, at most 50 characters"),
    bad("chief_answers"; type == "boolean"; "must be true or false"),
    bad("reap_on_exit"; type == "boolean"; "must be true or false"),
    bad("chief_answer_seconds"; posint; "must be an integer of at least 1"),
    bad("librarian_timeout_seconds"; posint and . <= 86400; "must be an integer from 1 to 86400"),
    (select(has("knowledge")) | .knowledge | knowledge_problems),
    (select(has("security")) | .security | security_problems),
    (select(has("team_identity")) | .team_identity | identity_problems("team_identity")),
    (select(has("eng_git_identity") and .eng_git_identity != null) | .eng_git_identity | identity_problems("eng_git_identity"))
  ) end
'

DENY_RULES='["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)","Bash(git push -f:*)","Bash(git push --no-verify:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git commit --no-verify:*)","Bash(git commit -n:*)","Bash(git config:*)","Bash(git -c:*)","Bash(git -*)","Bash(git --work-tree:*)","Bash(git --git-dir:*)","Bash(git replace:*)","Bash(git * --no-v*)","Bash(git commit -n*)","Bash(git commit * -n*)","Bash(git push *refs/heads/*)","Bash(git push *:heads/*)","Bash(git push * main)","Bash(git push * master)","Bash(git push * main *)","Bash(git push * master *)","Bash(git push *:main)","Bash(git push *:master)","Bash(git push *+main)","Bash(git push *+master)","Bash(git push *:main *)","Bash(git push *:master *)","Bash(git push *+main *)","Bash(git push *+master *)","Bash(git push * --force)","Bash(git push * --force *)","Bash(git push * -f)","Bash(git push * -f *)","Bash(git push *--m*)","Bash(git push *--b*)","Bash(git push *--al*)"]'

_TEAM_ROLES_CHECKS='
def strs: type == "array" and all(.[]; type == "string");
def inner: if type == "string" and test("^Bash\\(.*\\)$") then .[5:-1] else null end;
def stem: if endswith(":*") or endswith(" *") then .[:-2] else . end | sub("\\s+$"; "");
def dcmd: inner | if . == null then null else stem end;
def reaches($d; $l): $l == $d or ($l | startswith($d + " ")) or (($d | startswith($l)) and (($d | startswith("gh")) or ($l | contains(" "))));
def grant_problem($deny):
  if . == "Bash" then "is bare Bash"
  elif inner == null then null
  else (inner | stem) as $l
    | if $l == "" then "has an empty command"
      elif ($l | contains("*")) then "has a wildcard other than one trailing :* or a trailing space and *"
      elif any($deny[] | dcmd | select(. != null); reaches(.; $l)) then "reaches a command the team denies"
      else null end
  end;
def rbad($n; $k; ok; $why): select(has($k) and (.[$k] | ok | not)) | "roles.\($n).\($k) \($why)";
def role_problems($n):
  if type != "object" then "roles.\($n) must be an object" else (
    (keys_unsorted[] | select(. as $k | ["agent","label","allowed_tools","mcp_servers","proof"] | any(.[]; . == $k) | not) | "roles.\($n).\(.) is not a known key"),
    (select(has("agent") | not) | "roles.\($n).agent is required"),
    (select(has("label") | not) | "roles.\($n).label is required"),
    rbad($n; "agent"; type == "string" and test("^[A-Za-z0-9][A-Za-z0-9._-]*$"); "must be an agent file name without a path or .md"),
    (select(has("label") and .label != "role:\($n)") | "roles.\($n).label must be role:\($n)"),
    rbad($n; "allowed_tools"; strs and length > 0 and all(.[]; length > 0); "must be a non-empty array of non-empty strings; omit it to use eng_allowed_tools"),
    (select(has("allowed_tools") and (.allowed_tools | strs)) | .allowed_tools[] | . as $g | grant_problem($deny) as $w | select($w != null) | "roles.\($n).allowed_tools grants \($g), which \($w)"),
    rbad($n; "mcp_servers"; type == "object" and all(.[]; type == "object"); "must be an object of MCP server objects"),
    rbad($n; "proof"; . == null or . == "screenshots"; "must be \"screenshots\" or null")
  ) end;
if type != "object" then "roles must be an object" else (
  to_entries[]
  | .key as $n
  | if ($n | test("^[a-z0-9][a-z0-9-]*$") | not) then "roles.\($n) is not a valid role name"
    elif $n == "eng" then "roles.eng is implicit and cannot be configured"
    else .value | role_problems($n) end
) end
'

_team_roles_problems() {
  local roles="$1" deny="$2" line dir name agent
  jq -r --argjson deny "$deny" "$_TEAM_ROLES_CHECKS" <<<"$roles" || return 1
  dir="${TEAM_AGENTS_DIR:-$HOME/.claude/agents}"
  while IFS=$'\t' read -r name agent; do
    [ -n "$name" ] || continue
    case "$agent" in '' | *[!A-Za-z0-9._-]* | .*) continue ;; esac
    [ -f "$dir/$agent.md" ] || printf 'roles.%s.agent %s.md not found in %s\n' "$name" "$agent" "$dir"
  done <<<"$(jq -r 'to_entries[]? | [.key, (.value.agent // "")] | @tsv' <<<"$roles" 2>/dev/null)"
}

team_roles_check() {
  local problems line roles="${1:-}"
  _team_need_cfg || return 2
  if [ -z "$roles" ]; then roles="$(jq -c '.roles' <<<"$TEAM_CFG")" || return 2; fi
  [ "$roles" != '{}' ] || return 0
  problems="$(_team_roles_problems "$roles" "$DENY_RULES")" || return 2
  [ -n "$problems" ] || return 0
  while IFS= read -r line; do
    echo "team: config: $line" >&2
  done <<<"$problems"
  return 1
}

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
  local dir file err rc=0 line problems merged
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
  merged="$(jq -rc --argjson defaults "$_TEAM_CFG_DEFAULTS" "$_TEAM_CFG_MERGE" "$file")" || return 1
  TEAM_CFG="${merged%%$'\n'*}"
  export TEAM_CFG
  merged="${merged#*$'\n'}"
  _TEAM_CFG_SCALARS_OF="$TEAM_CFG"
  _TEAM_CFG_SCALARS=$'\n'
  case "$merged" in *$'\n'*) _TEAM_CFG_SCALARS=$'\n'"${merged#*$'\n'}"$'\n' ;; esac
  team_roles_check "${merged%%$'\n'*}" || { unset TEAM_CFG; return 2; }
}

_TEAM_CFG_MERGE='
$defaults * .
| tojson, (.roles | tojson),
  (to_entries[]
   | select((.key | test("^[a-z_]+$")) and (.value | type | IN("string", "number", "boolean")))
   | select(.value | tostring | test("[\n\t]") | not)
   | "\(.key)\t\(.value)")
'

_team_cfg_scalar() {
  local key="${1#.}" rest
  case "$1" in .?*) ;; *) return 1 ;; esac
  case "$key" in *[!abcdefghijklmnopqrstuvwxyz_]*) return 1 ;; esac
  [ "${_TEAM_CFG_SCALARS_OF-}" = "$TEAM_CFG" ] || return 1
  case "${_TEAM_CFG_SCALARS-}" in *$'\n'"$key"$'\t'*) ;; *) return 1 ;; esac
  rest="${_TEAM_CFG_SCALARS#*$'\n'"$key"$'\t'}"
  printf '%s\n' "${rest%%$'\n'*}"
}

team_cfg() {
  local path="${1:-}"
  _team_need_cfg || return 2
  _team_cfg_scalar "$path" && return 0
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

_team_deadline_limit() {
  local limit="$1" left
  if [ -z "${TEAM_DEADLINE:-}" ]; then
    printf '%s\n' "$limit"
    return 0
  fi
  left=$((TEAM_DEADLINE - $(date +%s)))
  [ "$left" -ge 1 ] || return 1
  if [ "$limit" -eq 0 ] || [ "$left" -lt "$limit" ]; then limit="$left"; fi
  printf '%s\n' "$limit"
}

team_gh_timed() {
  local limit="${1:-}" out="${2:-}" pid watcher="" rc=0 cap budget_bound=0
  case "$limit" in '' | *[!0-9]*)
    echo "team: gh_timed: usage: team_gh_timed <seconds> <out-file> <gh args>" >&2
    return 2
    ;;
  esac
  [ -n "$out" ] || {
    echo "team: gh_timed: usage: team_gh_timed <seconds> <out-file> <gh args>" >&2
    return 2
  }
  shift 2
  cap="$limit"
  limit="$(_team_deadline_limit "$limit")" || {
    : >"$out"
    echo "time budget spent" >"$out.err"
    return 124
  }
  [ "$limit" -eq "$cap" ] || budget_bound=1
  gh "$@" >"$out" 2>"$out.err" &
  pid=$!
  if [ "$limit" -gt 0 ]; then
    (
      sleep "$limit"
      kill "$pid"
    ) >/dev/null 2>&1 &
    watcher=$!
  fi
  wait "$pid" 2>/dev/null || rc=$?
  if [ -n "$watcher" ]; then
    kill "$watcher" >/dev/null 2>&1 || :
    wait "$watcher" >/dev/null 2>&1 || :
  fi
  if [ "$rc" -eq 143 ] && [ "$budget_bound" -eq 1 ]; then
    echo "time budget spent" >"$out.err"
    return 124
  fi
  return "$rc"
}

team_bounded() {
  local secs="$1" tool pid watcher rc=0
  shift
  tool="$(command -v timeout || command -v gtimeout || true)"
  if [ -n "$tool" ]; then
    "$tool" -k 5 "$secs" "$@"
    return
  fi
  "$@" &
  pid=$!
  (
    sleep "$secs"
    kill "$pid"
  ) >/dev/null 2>&1 &
  watcher=$!
  wait "$pid" || rc=$?
  pkill -P "$watcher" >/dev/null 2>&1 || :
  kill "$watcher" >/dev/null 2>&1 || :
  [ "$rc" -ne 143 ] || rc=124
  return "$rc"
}

team_scope_init() {
  local dir="${1:-}" limit="${2:-0}"
  case "$limit" in '' | *[!0-9]*) dir="" ;; esac
  if [ -z "$dir" ]; then
    echo "team: scope: usage: team_scope_init <scratch-dir> [gh-timeout-seconds]" >&2
    return 2
  fi
  TEAM_SCOPE_DIR="$dir/scope"
  TEAM_SCOPE_TIMEOUT="$limit"
  if [ -e "$TEAM_SCOPE_DIR" ] || [ -L "$TEAM_SCOPE_DIR" ]; then rm -rf "$TEAM_SCOPE_DIR" || return 1; fi
  mkdir -p "$TEAM_SCOPE_DIR" || {
    echo "team: scope: cannot create $TEAM_SCOPE_DIR" >&2
    return 1
  }
}

_team_scope_fail() {
  echo "team: scope: $1: $2" >&2
  return 1
}

_team_scope_search() {
  local owner="$1" topic="$2" out="$TEAM_SCOPE_DIR/search.json" rc=0 detail count
  team_gh_timed "${TEAM_SCOPE_TIMEOUT:-0}" "$out" search repos --owner "$owner" --topic "$topic" \
    --json fullName,isArchived --limit "$_TEAM_SCOPE_LIMIT" || rc=$?
  if [ "$rc" -eq 143 ] && [ "${TEAM_SCOPE_TIMEOUT:-0}" -gt 0 ]; then
    _team_scope_fail "$owner" "gh search repos timed out after ${TEAM_SCOPE_TIMEOUT}s"
    return
  fi
  if [ "$rc" -ne 0 ]; then
    detail="$(head -n 1 "$out.err" 2>/dev/null | cut -c1-200)"
    _team_scope_fail "$owner" "gh search repos failed (exit $rc): $detail"
    return
  fi
  if ! jq -e 'type == "array" and all(.[]; type == "object" and (.isArchived | type == "boolean")
      and (.fullName | type == "string" and test("\\A[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\\z")))' "$out" >/dev/null 2>&1; then
    _team_scope_fail "$owner" "gh search repos returned malformed JSON"
    return
  fi
  count="$(jq 'length' "$out")" || {
    _team_scope_fail "$owner" "gh search repos returned unreadable JSON"
    return
  }
  if [ "$count" -ge "$_TEAM_SCOPE_LIMIT" ]; then
    printf '%s\n' "$owner" | tr '[:upper:]' '[:lower:]' >>"$TEAM_SCOPE_DIR/truncated.txt"
    _team_scope_fail "$owner" "gh search repos returned $count results, the search limit; the list may be cut off"
    return
  fi
  jq -r '.[] | select(.isArchived | not) | .fullName' "$out" >>"$TEAM_SCOPE_DIR/repos.raw"
}

team_scope_resolve() {
  local topic owners owner failed=0 done_rc
  _team_need_cfg || return 2
  topic="$(team_cfg .allow_topic)" || return 2
  [ -n "$topic" ] || return 0
  if [ -z "${TEAM_SCOPE_DIR:-}" ] || [ ! -d "$TEAM_SCOPE_DIR" ]; then
    echo "team: scope: cache not initialised (call team_scope_init <scratch-dir> after team_config_load)" >&2
    return 2
  fi
  if [ -f "$TEAM_SCOPE_DIR/done" ]; then
    done_rc="$(cat "$TEAM_SCOPE_DIR/done")" || return 2
    return "$done_rc"
  fi
  : >"$TEAM_SCOPE_DIR/repos.raw"
  : >"$TEAM_SCOPE_DIR/failed.txt"
  : >"$TEAM_SCOPE_DIR/truncated.txt"
  owners="$(team_cfg '.owners[]')" || return 2
  while IFS= read -r owner; do
    _team_scope_search "$owner" "$topic" && continue
    failed=1
    printf '%s\n' "$owner" | tr '[:upper:]' '[:lower:]' >>"$TEAM_SCOPE_DIR/failed.txt"
  done <<<"$owners"
  LC_ALL=C sort -f -u "$TEAM_SCOPE_DIR/repos.raw" >"$TEAM_SCOPE_DIR/repos.txt" || return 2
  printf '%s\n' "$failed" >"$TEAM_SCOPE_DIR/done.tmp" && mv "$TEAM_SCOPE_DIR/done.tmp" "$TEAM_SCOPE_DIR/done" || return 2
  return "$failed"
}

team_scope_failed() {
  local rc=0
  team_scope_resolve || rc=$?
  [ "$rc" -le 1 ] || return "$rc"
  [ ! -f "$TEAM_SCOPE_DIR/failed.txt" ] || cat "$TEAM_SCOPE_DIR/failed.txt"
}

_team_in_topic_scope() {
  local repo="$1" topic owner rc=0 grc=0
  topic="$(team_cfg .allow_topic)" || return 2
  [ -n "$topic" ] || return 0
  team_scope_resolve || rc=$?
  [ "$rc" -le 1 ] || return 2
  owner="$(printf '%s' "${repo%%/*}" | tr '[:upper:]' '[:lower:]')"
  grep -Fxq -- "$owner" "$TEAM_SCOPE_DIR/failed.txt" || grc=$?
  case "$grc" in
    0)
      echo "team: scope: $repo: topic scope unavailable for $owner" >&2
      return 2
      ;;
    1) ;;
    *) return 2 ;;
  esac
  REPO="$repo" awk 'BEGIN { want = tolower(ENVIRON["REPO"]) } tolower($0) == want { found = 1 } END { exit !found }' "$TEAM_SCOPE_DIR/repos.txt"
}

team_scope_repos() {
  local topic rc=0 repo arc
  _team_need_cfg || return 2
  topic="$(team_cfg .allow_topic)" || return 2
  if [ -z "$topic" ]; then
    echo "team: scope: allow_topic is not set, so the scope is every repo allow_repos allows" >&2
    return 2
  fi
  team_scope_resolve || rc=$?
  [ "$rc" -le 1 ] || return "$rc"
  while IFS= read -r repo; do
    [ -n "$repo" ] || continue
    arc=0
    team_repo_allowed "$repo" || arc=$?
    case "$arc" in
      0) printf '%s\n' "$repo" ;;
      1) ;;
      *) return 2 ;;
    esac
  done <"$TEAM_SCOPE_DIR/repos.txt"
  return "$rc"
}

team_repo_allowed() {
  local rc=0
  team_repo_allowed_local "${1:-}" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  _team_in_topic_scope "${1:-}"
}

team_repo_allowed_local() {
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
    0 | 1) return "$rc" ;;
  esac
  echo "team: repo allow check failed for $repo (jq exit $rc)" >&2
  return 2
}

team_repo_learnable() {
  local repo="${1:-}" rc=0 cfgrepo
  team_repo_allowed "$repo" || rc=$?
  [ "$rc" -eq 1 ] || return "$rc"
  cfgrepo="$(_team_config_repo)" || return 2
  rc=0
  jq -e --arg repo "$repo" --arg cfgrepo "$cfgrepo" '
    ($repo | ascii_downcase) as $r
    | def hit($e):
        ($e | ascii_downcase) as $e
        | if ($e | endswith("/*")) then ($r | split("/")[0]) == ($e | split("/")[0]) else $r == $e end;
      ((.engine_repo | ascii_downcase) == $r)
      and ((any(.deny_repos[]; hit(.))) | not)
      and (($cfgrepo == "") or ($cfgrepo != $r))
  ' <<<"$TEAM_CFG" >/dev/null || rc=$?
  case "$rc" in
    0 | 1) return "$rc" ;;
  esac
  echo "team: learn check failed for $repo (jq exit $rc)" >&2
  return 2
}

team_state_path() {
  printf '%s\n' "${TEAM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/team}"
}

team_state_dir() {
  local dir="${TEAM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/team}" err
  if [ ! -d "$dir" ]; then
    err="$(mkdir -p "$dir" 2>&1)" || {
      echo "team: cannot create state dir $dir: $err" >&2
      return 1
    }
  fi
  printf '%s\n' "$dir"
}

team_key() {
  local repo="${1:-}" n="${2:-}" repo_ok=0 n_ok=0
  case "$repo" in
    '' | /* | */ | */*/* | *[!A-Za-z0-9._/-]*) ;;
    */*) repo_ok=1 ;;
  esac
  if [ "$repo_ok" -ne 1 ]; then
    echo "team: key: repo must be owner/repo, got '$repo'" >&2
    return 1
  fi
  case "$n" in '' | *[!0-9]*) n_ok=0 ;; *) n_ok=1 ;; esac
  if [ "$n_ok" -ne 1 ]; then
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
  local pid=""
  { IFS= read -r pid <"$1/pid"; } 2>/dev/null || true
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
  pid=""
  { IFS= read -r pid <"$lock/pid"; } 2>/dev/null || true
  if [ "$pid" != "$$" ]; then
    echo "team: lock not held by this process ($lock)" >&2
    return 1
  fi
  rm -rf "$lock"
}

team_spawn_detached() {
  local log="$1"
  shift
  command -v perl >/dev/null 2>&1 || {
    echo "team: perl is needed to start a detached run and was not found" >&2
    return 1
  }
  perl -MPOSIX -e 'my $log = shift; POSIX::setsid() != -1 or die "team: setsid: $!\n"; open(my $in, "<", "/dev/null") or die "team: /dev/null: $!\n"; open(my $out, ">>", $log) or die "team: $log: $!\n"; defined(my $pid = fork) or die "team: fork: $!\n"; exit 0 if $pid; $SIG{HUP} = "IGNORE"; open(STDIN, "<&", $in) and open(STDOUT, ">&", $out) and open(STDERR, ">&", $out) or die "team: redirect: $!\n"; exec @ARGV or die "team: exec $ARGV[0]: $!\n"' -- "$log" "$@"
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

team_pass_agents() {
  local name="${1:-}" out="${2:-}" kind="${3:-}" def
  if [ -z "$name" ] || [ -z "$out" ]; then
    echo "team: pass: usage: team_pass_agents <agent> <out> [notools]" >&2
    return 1
  fi
  def="${TEAM_AGENTS_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/agents}/$name.md"
  [ -f "$def" ] || {
    echo "team: pass: cannot read the $name agent card $def" >&2
    return 1
  }
  awk 'BEGIN { n = 0 } /^---$/ && n < 2 { n++; next } n == 1 { print "meta\t" $0; next } n == 2 { print "body\t" $0 }' "$def" |
    jq -R -s --arg name "$name" --arg kind "$kind" '
      def csv: split(",") | map(gsub("^ +| +$"; ""));
      split("\n") | map(select(length > 0) | split("\t") | {k: .[0], v: (.[1:] | join("\t"))}) as $l
      | ($l | map(select(.k == "meta") | .v | capture("^(?<key>[A-Za-z]+): *(?<val>.*)$")) | map({(.key): .val}) | add // {}) as $m
      | if ($m.description // "") == "" then error("the card has no description") else
        {($name): ({description: $m.description, prompt: (($l | map(select(.k == "body") | .v) | join("\n") | ltrimstr("\n"))
            + (if $kind == "notools" then "\n\nThis pass has no tools. Ignore any instruction above to read files, search or run commands, and work only from the input on standard input." else "" end))}
          + (if $kind != "notools" and $m.tools != null then {tools: ($m.tools | csv)} else {} end)
          + (if $m.disallowedTools != null then {disallowedTools: ($m.disallowedTools | csv)} else {} end)
          + (if $m.model != null then {model: $m.model} else {} end))}
        end' >"$out"
}

team_pass_settings() {
  local out="${1:-}" kind="${2:-}"
  case "$kind" in
    "") jq -n '{disableAllHooks: true}' >"$out" ;;
    files)
      jq -n '{disableAllHooks: true, permissions: {blockReadsOutsideWorkingDirectories: true,
        deny: ["Edit(~/.claude/**)", "Edit(~/Github/do-no-work/claude/hooks/**)"]}}' >"$out"
      ;;
    *)
      echo "team: pass: usage: team_pass_settings <out> [files]" >&2
      return 1
      ;;
  esac
}

team_pass_files() {
  local agent="${1:-}" dir="${2:-}" kind="${3:-}" settings_kind=""
  case "$kind" in
    notools) ;;
    files) settings_kind=files kind="" ;;
    *)
      echo "team: pass: usage: team_pass_files <agent> <dir> <notools|files>" >&2
      return 1
      ;;
  esac
  mkdir -p "$dir" || {
    echo "team: pass: cannot create $dir" >&2
    return 1
  }
  team_pass_settings "$dir/pass-settings.json" "$settings_kind" && team_pass_agents "$agent" "$dir/pass-agents.json" "$kind"
}

_team_record_write() {
  local file="$1" tmp="$2" filter="$3"
  shift 3
  if [ -f "$file" ]; then
    jq -c "$@" "$filter" "$file" >"$tmp" 2>&1 || return 1
  else
    printf '{}\n' | jq -c "$@" "$filter" >"$tmp" 2>&1 || return 1
  fi
  local line="" extra=""
  { IFS= read -r line && ! IFS= read -r extra; } <"$tmp" || return 1
  case "$line" in '{'*'}') return 0 ;; esac
  return 1
}

team_record() {
  local key="${1:-}" filter="${2:-}" dir file tmp
  shift 2 || {
    echo "team: record: usage: team_record <key> <jq-filter> [jq args]" >&2
    return 1
  }
  case "$key" in
    '' | [!A-Za-z0-9_]* | *[!A-Za-z0-9._-]*)
      echo "team: record: invalid key '$key'" >&2
      return 1
      ;;
  esac
  dir="${TEAM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/team}/runs"
  [ -d "$dir" ] || mkdir -p "$dir" || {
    echo "team: cannot create state dir $dir" >&2
    return 1
  }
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

team_now() {
  local now="${TEAM_NOW:-}"
  if [ -z "$now" ]; then
    date -u +%Y-%m-%dT%H:%M:%SZ
    return
  fi
  case "$now" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) printf '%s\n' "$now" ;;
    *)
      echo "team: TEAM_NOW must be YYYY-MM-DDTHH:MM:SSZ, got '$now'" >&2
      return 1
      ;;
  esac
}

_team_verify_call() {
  local out="$1"
  shift
  team_gh_timed "${TEAM_VERIFY_GH_TIMEOUT:-30}" "$out" "$@"
}

_team_verify_reason() {
  local file="$1" rc="$2" line
  if [ "$rc" -eq 143 ]; then
    printf 'gh timed out'
    return
  fi
  line="$(head -n 1 "$file.err" 2>/dev/null | tr '\n\r\t' '   ' | tr -d '\000-\037\177' | cut -c1-160 | sed 's/[[:space:]]*$//')"
  if [ -n "$line" ]; then printf '%s' "$line"; else printf 'gh exited %s' "$rc"; fi
}

_team_verify_skills_dir() {
  local out="$1" rc=0
  _team_verify_call "$out" api "repos/$2/contents/.claude/skills" || rc=$?
  return "$rc"
}

_team_verify_lookup() {
  local repo="$1" tmp="$2" rc=0 names name
  _team_verify_skills_dir "$tmp/dir" "$repo" || rc=$?
  if [ "$rc" -ne 0 ]; then
    if grep -q 'HTTP 404' "$tmp/dir.err" 2>/dev/null; then
      printf 'without\t\n'
    else
      printf 'unknown\t%s\n' "$(_team_verify_reason "$tmp/dir" "$rc")"
    fi
    return 0
  fi
  names="$(jq -r 'if type == "array" then .[] | select(.type == "dir" and (.name | test("^verify-[A-Za-z0-9._-]+$"))) | .name elif type == "object" then empty else error("unexpected") end' "$tmp/dir" 2>/dev/null)" || {
    printf 'unknown\tunreadable answer for .claude/skills\n'
    return 0
  }
  for name in $names; do
    rc=0
    _team_verify_call "$tmp/skill" api "repos/$repo/contents/.claude/skills/$name/SKILL.md" || rc=$?
    if [ "$rc" -eq 0 ]; then
      printf 'with\t\n'
      return 0
    fi
    grep -q 'HTTP 404' "$tmp/skill.err" 2>/dev/null && continue
    printf 'unknown\t%s\n' "$(_team_verify_reason "$tmp/skill" "$rc")"
    return 0
  done
  printf 'without\t\n'
}

team_verify_probe() {
  local repo="${1:-}" tmp
  if ! grep -Eq '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' <<<"$repo"; then
    echo "team: verify: repo must be owner/repo, got '$repo'" >&2
    return 2
  fi
  tmp="$(mktemp -d)" || {
    echo "team: verify: cannot create a scratch directory" >&2
    return 2
  }
  _team_verify_lookup "$repo" "$tmp"
  rm -rf "$tmp"
}

_team_verify_owner_repos() {
  local owner="$1" dir="$2" rc=0 count
  _team_verify_call "$dir/list" repo list "$owner" --no-archived --source --limit 1000 --json nameWithOwner || rc=$?
  if [ "$rc" -ne 0 ]; then
    _team_verify_reason "$dir/list" "$rc" >"$dir/reason"
    return 1
  fi
  count="$(jq -r 'if type == "array" and all(.[]; (.nameWithOwner | type) == "string") then length else error("unexpected") end' "$dir/list" 2>/dev/null)" || {
    echo "unreadable repository list" >"$dir/reason"
    return 1
  }
  if [ "$count" -ge 1000 ]; then
    echo "the listing holds 1000 repos and may be cut off" >"$dir/reason"
    return 1
  fi
  jq -r '.[].nameWithOwner' "$dir/list"
}

_team_verify_entry_repos() {
  local dir="$1" entry owner
  while IFS= read -r entry; do
    case "$entry" in
      */\*)
        owner="${entry%/\*}"
        _team_verify_owner_repos "$owner" "$dir" || printf '%s\tunknown\t%s\n' "$entry" "$(cat "$dir/reason")" >>"$dir/failed.tsv"
        ;;
      *) printf '%s\n' "$entry" ;;
    esac
  done < <(team_cfg '.allow_repos[]')
}

_team_verify_allowed_only() {
  local dir="$1" repo rc err
  while IFS= read -r repo; do
    rc=0
    err="$(team_repo_allowed "$repo" 2>&1)" || rc=$?
    case "$rc" in
      0) printf '%s\n' "$repo" ;;
      1) ;;
      *) printf '%s\tunknown\t%s\n' "$repo" "$(awk 'NR == 1 { print substr($0, 1, 160) }' <<<"$err")" >>"$dir/failed.tsv" ;;
    esac
  done
}

_team_verify_topic_repos() {
  local dir="$1" rc=0 owner
  if [ -z "${TEAM_SCOPE_DIR:-}" ] || [ ! -d "$TEAM_SCOPE_DIR" ]; then
    team_scope_init "$dir" "${TEAM_VERIFY_GH_TIMEOUT:-30}" || return 2
  fi
  team_scope_repos || rc=$?
  [ "$rc" -le 1 ] || return 2
  for owner in $(team_scope_failed); do
    printf '%s/*\tunknown\ttopic search failed for %s\n' "$owner" "$owner" >>"$dir/failed.tsv"
  done
}

_team_verify_scope_repos() {
  local dir="$1" topic
  topic="$(team_cfg .allow_topic)" || return 2
  if [ -n "$topic" ]; then
    _team_verify_topic_repos "$dir"
    return
  fi
  _team_verify_entry_repos "$dir" | LC_ALL=C sort -u | _team_verify_allowed_only "$dir"
}

_team_verify_wait() {
  local pid
  for pid in $1; do
    wait "$pid" || :
  done
}

_team_verify_probe_all() {
  local dir="$1" repo i=0 pids=""
  while IFS= read -r repo; do
    [ -n "$repo" ] || continue
    i=$((i + 1))
    (
      line="$(team_verify_probe "$repo")" || line="$(printf 'unknown\tcannot probe %s' "$repo")"
      printf '%s\t%s\n' "$repo" "$line"
    ) >"$dir/cov/$i" 2>"$dir/cov/$i.err" &
    pids="$pids $!"
    if [ $((i % 10)) -eq 0 ]; then
      _team_verify_wait "$pids"
      pids=""
    fi
  done
  _team_verify_wait "$pids"
}

team_verify_report() {
  local dir="${1:-}" repos f
  _team_need_cfg || return 2
  if [ -z "$dir" ]; then
    echo "team: verify: usage: team_verify_report <scratch-dir>" >&2
    return 2
  fi
  mkdir -p "$dir/cov" || return 2
  : >"$dir/failed.tsv"
  repos="$(_team_verify_scope_repos "$dir")" || return 2
  printf '%s\n' "$repos" | _team_verify_probe_all "$dir"
  {
    cat "$dir/failed.tsv"
    for f in "$dir"/cov/*; do
      case "$f" in *.err | */\*) continue ;; esac
      cat "$f"
    done
  } | awk -F'\t' 'NF >= 2 { r = ($2 == "without") ? 0 : ($2 == "unknown") ? 1 : 2; print r "\t" $0 }' |
    LC_ALL=C sort -k1,1n -k2,2 | cut -f2- >"$dir/report.tsv" || return 2
  cat "$dir/report.tsv"
  ! awk -F'\t' '$2 == "unknown" { found = 1 } END { exit !found }' "$dir/report.tsv"
}

_TEAM_HARD_DENY='["Bash(rm:*)","Bash(sudo:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git push --force:*)","Bash(gh pr merge --admin:*)"]'
_TEAM_CHECKS_MAX_BYTES=20000

_TEAM_CHECKS_DEFS='
def pkg: {sub: ["test","ci","install"], run: true};
def known: {
  "pytest": {}, "ruff": {}, "mypy": {}, "black": {}, "flake8": {}, "isort": {}, "pyright": {},
  "eslint": {}, "tsc": {}, "jest": {}, "vitest": {}, "shellcheck": {}, "golangci-lint": {}, "gofmt": {}, "openspec": {},
  "prettier": {first: "--check"},
  "go": {sub: ["test","build","vet","fmt"]},
  "cargo": {sub: ["test","build","check","clippy","fmt","doc"]},
  "npm": pkg, "pnpm": pkg, "yarn": pkg,
  "make": {target: true},
  "uv": {via: "run"}
};
def interpreters: ["bash","sh","zsh","dash","python","python3","node","ruby","perl"];
def listed($l; $x): any($l[]; . == $x);
def words: split(" ") | map(select(length > 0));
def cmdtext: sub("^Bash\\("; "") | sub("\\)$"; "") | sub(":\\*$"; "") | sub(" \\*$"; "");
def denytext: cmdtext | split("*")[0];
def dedupe: reduce .[] as $r ([]; if listed(.; $r) then . else . + [$r] end);
def overlap($c; $d): ($c | startswith($d)) or ($d | startswith($c));
def opt: test("^[-+]");
def plain: test("^[A-Za-z0-9_][A-Za-z0-9_.-]*$");
def script_name: test("^[A-Za-z0-9][A-Za-z0-9:_-]*$");
def make_opt: test("^-j[0-9]*$|^(-k|-s|-n|-B|--keep-going|--silent)$");
def rel_path: ltrimstr("./") | split("/") | (length > 0 and all(.[]; test("^[A-Za-z0-9_.][A-Za-z0-9_.-]*$") and . != "." and . != ".."));
def script_path: contains("/") and rel_path;
def runner_problem:
  . as $w
  | known[$w[0]] as $s
  | if $s.via != null then
      (if length >= 3 and $w[1] == "run" and ($w[2] != "uv") and (known | has($w[2])) then ($w[2:] | runner_problem) else "uv is only allowed as uv run followed by a test or lint runner from the list" end)
    elif $s.target then
      (if length >= 2 and ($w[1] | plain) and all($w[2:][]; plain or make_opt) then null else "make needs the target straight after it, with no -f, --eval, -E or variable assignment: make test, make lint -j4" end)
    elif $s.sub != null then
      (if length < 2 then "\($w[0]) needs a subcommand: \(($s.sub + (if $s.run then ["run <script>"] else [] end)) | join(", "))"
       elif $w[1] == "run" and $s.run then (if length >= 3 and ($w[2] | script_name) then null else "\($w[0]) run needs the script name straight after run, before any option" end)
       elif listed($s.sub; $w[1]) then null
       else "\($w[0]) \($w[1]) is not allowed, use \(($s.sub + (if $s.run then ["run <script>"] else [] end)) | join(", "))" end)
    elif $s.first != null then
      (if length >= 2 and $w[1] == $s.first then null else "\($w[0]) must be written \($w[0]) \($s.first)" end)
    else null end;
def seg_problem:
  . as $w
  | if length == 0 then "empty command segment"
    elif ($w[0] | test("^[A-Za-z_][A-Za-z0-9_]*=")) then "a command cannot start with a variable assignment (\($w[0])): set it in a script, or list the name in env"
    elif $w[0] == "cd" then (if length == 2 and ($w[1] | rel_path) then null else "cd takes one directory inside the repo, with no .. and no leading /" end)
    elif ($w[0] | contains("/")) then (if ($w[0] | script_path) then null else "\($w[0]) is not a script path from the repo root (no leading /, no ..)" end)
    elif listed(interpreters; $w[0]) then
      (if length >= 2 and ($w[1] | script_path) and all($w[2:][]; opt | not) then null
       else "\($w[0]) is only allowed as \($w[0]) <script path from the repo root, such as scripts/x or ./x> with no word starting with - or + after it, never -c, -e, -m or --eval" end)
    elif (known | has($w[0])) then runner_problem
    else "\($w[0]) is not a known test or lint runner and not a script path from the repo root (the runners are listed in docs/team.md)"
    end;
def rule_problem($deny):
  . as $r
  | if type != "string" then "rule \(tojson) is not a string"
    elif ($r | test("^Bash\\([A-Za-z0-9_./][A-Za-z0-9_./:*=@+ -]*\\)$") | not) then "\($r): must be Bash(<command>) with a command word first and only letters, digits, _ . / : * = @ + - and space"
    elif ($r | length) > 106 then "\($r): at most 100 characters between the brackets"
    else
      ($r | cmdtext) as $c
      | if ($c | contains("*")) then "\($r): a wildcard is only allowed as :* or a space and * at the very end of the rule"
        else
          ($c | words) as $w
          | (if $w[0] == "cd" then "cd is a shell builtin and needs no rule" else ($w | seg_problem) end) as $p
          | if $p != null then "\($r): \($p)"
            else ([$deny[] | select(. as $d | overlap($c; $d | denytext))] | first // null) as $hit
              | if $hit != null then "\($r): overlaps the deny rule \($hit)" else null end
            end
        end
    end;
def takew: if length > 0 and (.[0] | test("^[a-z][a-z0-9_-]*$")) then [.[0]] + (.[1:] | takew) else [] end;
def rule_words:
  . as $w
  | if $w[0] == "cd" then empty
    elif ($w[0] | contains("/")) then [$w[0]]
    elif listed(interpreters; $w[0]) then [$w[0], $w[1]]
    else
      known[$w[0]] as $s
      | if $s.via != null then ["uv", "run"] + ($w[2:] | rule_words)
        elif $s.target or $s.first != null then [$w[0], $w[1]]
        elif $s.sub != null then (if $w[1] == "run" and $s.run then $w[0:3] else $w[0:2] end)
        else [$w[0]] + ($w[1:3] | takew)
        end
    end;
def script_of:
  . as $w
  | if $w[0] == "cd" then empty
    elif ($w[0] | contains("/")) then ($w[0] | ltrimstr("./"))
    elif listed(interpreters; $w[0]) then ($w[1] | ltrimstr("./"))
    else empty end;
def normredir: gsub("[0-9]*[<>]&[0-9-]*"; " ") | gsub("&>>?"; ">") | gsub("\\|&"; "|");
def segments: normredir | [splits("&&|\\|\\||[;|&]")];
def seg_rule: words as $w | ($w | seg_problem) as $p | if $p != null then error($p) else ($w | rule_words | "Bash(\(join(" ")):*)") end;
def derive_rules:
  if test("\\$\\(|`|<\\(|>\\(") then error("cannot derive a rule from a command with command substitution")
  else
    segments as $s
    | ([$s | to_entries[] | select((.value | words)[0] == "cd") | .key] | first) as $cd
    | if $cd != null and any($s[$cd + 1:][]; (words | script_of) != null)
      then error("a script path after cd is resolved from the repo root, not the directory cd entered: run the script before the cd or have it change directory itself")
      else [$s[] | seg_rule] | dedupe end
  end;
def ref($i): "check \($i + 1)" + (if (.name | type) == "string" then " (\(.name))" else "" end);
def run_problems($r; $deny):
  if (.run | type) != "string" or (.run | length) < 1 or (.run | length) > 400 then "\($r): run must be a string of 1 to 400 characters"
  elif (.run | explode | any(. < 32 or . == 127)) then "\($r): run must be a single line without control characters"
  else (try (.run | derive_rules[] | rule_problem($deny) | select(. != null) | "\($r): \(.)") catch "\($r): \(.)") end;
def check_problems($deny; $i):
  if type != "object" then "check \($i + 1) is not an object"
  else
    ref($i) as $r
    | (keys_unsorted[] as $k | select(listed(["name","run","timeout"]; $k) | not) | "\($r): unknown key \"\($k)\""),
      (if (.name | type) != "string" or (.name | test("^[a-z0-9][a-z0-9_-]{0,31}$") | not) then "\($r): name must match ^[a-z0-9][a-z0-9_-]{0,31}$"
       elif .name == "comments" then "\($r): the name comments is reserved for the built-in comment check"
       elif .name == "pre-commit" then "\($r): the name pre-commit is reserved for the built-in pre-commit re-run" else empty end),
      run_problems($r; $deny),
      (if has("timeout") and ((.timeout | type) != "number" or .timeout != (.timeout | floor) or .timeout < 1 or .timeout > 3600) then "\($r): timeout must be an integer from 1 to 3600 seconds" else empty end)
  end;
def list_problems($deny):
  if type != "array" then "checks must be an array"
  elif length > 12 then "at most 12 checks"
  else
    . as $cs
    | (range(0; length) as $i | $cs[$i] | check_problems($deny; $i)),
      ([.[] | select(type == "object") | .name | strings] | group_by(.)[] | select(length > 1) | "duplicate check name \(.[0])")
  end;
def env_denied: ascii_upcase | test("TOKEN|SECRET|KEY|PASSWORD|PASSWD|CREDENTIAL|^AWS_|^SSH_|^GH_|^GITHUB_|^ANTHROPIC_|^CLAUDE|^GIT_|^LD_|^DYLD_|^BASH_|^XDG_|^NPM_CONFIG_|^(HOME|PATH|IFS|ENV|SHELLOPTS|BASHOPTS|PS4|PROMPT_COMMAND|CDPATH|GLOBIGNORE)$");
def env_problems:
  if type != "array" then "env must be an array"
  elif length > 20 then "at most 20 env names"
  else
    .[] | if type != "string" or (test("^[A-Za-z_][A-Za-z0-9_]{0,63}$") | not) then "env name \(tojson) must match ^[A-Za-z_][A-Za-z0-9_]{0,63}$"
          elif env_denied then "env \(.) is not allowed: a name with TOKEN, SECRET, KEY, PASSWORD, CREDENTIAL, AWS_, SSH_, GH_, GITHUB_, ANTHROPIC_, CLAUDE, GIT_, LD_, DYLD_ or BASH_, or a shell variable such as HOME or PATH, is never passed"
          else empty end
  end;
def problems($deny):
  if type != "object" then "top level must be a JSON object"
  else
    (keys_unsorted[] as $k | select(listed(["checks","allow","env"]; $k) | not) | "unknown key \"\($k)\""),
    (if has("checks") then (.checks | list_problems($deny)) else empty end),
    (if has("env") then (.env | env_problems) else empty end),
    (if has("allow") then (.allow | if type != "array" then "allow must be an array" elif length > 40 then "at most 40 allow rules" else (.[] | rule_problem($deny) | select(. != null) | "allow: \(.)") end) else empty end)
  end;
'

_TEAM_CHECKS_PARSE="$_TEAM_CHECKS_DEFS"'
($deny + $hard) as $all
| (first(problems($all)) // null) as $p
| if $p != null then {error: $p}
  else {declared: true,
        checks: [(.checks // [])[] | {name, run, timeout: (.timeout // null)}],
        allow: ((.allow // []) | dedupe),
        env: ((.env // []) | dedupe),
        derived: ([(.checks // [])[] | .run | derive_rules[]] | dedupe),
        scripts: ([(.allow // [])[] | cmdtext | words | script_of] + [(.checks // [])[] | .run | segments[] | words | script_of] | dedupe)}
  end
'

_TEAM_CHECKS_SUGGEST="$_TEAM_CHECKS_DEFS"'
($deny + $hard) as $all
| $cmd
| [segments[] | try seg_rule catch empty]
| dedupe[]
| select(rule_problem($all) == null)
'

team_checks_parse() {
  local file="${1:-}" deny="${2:-[]}" size out err
  if [ ! -f "$file" ]; then
    echo "invalid .claude/team.json: $file does not exist" >&2
    return 1
  fi
  size="$(wc -c <"$file" | tr -d ' ')"
  if [ "$size" -gt "$_TEAM_CHECKS_MAX_BYTES" ]; then
    echo "invalid .claude/team.json: larger than $_TEAM_CHECKS_MAX_BYTES bytes" >&2
    return 1
  fi
  if ! jq -e . "$file" >/dev/null 2>&1; then
    echo "invalid .claude/team.json: not valid JSON" >&2
    return 1
  fi
  out="$(jq -c --argjson deny "$deny" --argjson hard "$_TEAM_HARD_DENY" "$_TEAM_CHECKS_PARSE" "$file")" || {
    echo "team: checks: cannot evaluate .claude/team.json" >&2
    return 2
  }
  err="$(jq -r '.error // empty' <<<"$out")"
  if [ -n "$err" ]; then
    echo "invalid .claude/team.json: $err" >&2
    return 1
  fi
  printf '%s\n' "$out"
}

team_checks_suggest() {
  local cmd="${1:-}" deny="${2:-[]}"
  jq -nr --arg cmd "$cmd" --argjson deny "$deny" --argjson hard "$_TEAM_HARD_DENY" "$_TEAM_CHECKS_SUGGEST"
}

team_gh_file() {
  local repo="${1:-}" sha="${2:-}" path="${3:-}" out="${4:-}" rc=0
  gh api -H 'Accept: application/vnd.github.raw' "repos/$repo/contents/$path?ref=$sha" >"$out" 2>"$out.err" || rc=$?
  if [ "$rc" -eq 0 ]; then
    rm -f "$out.err"
    return 0
  fi
  rm -f "$out"
  if grep -q 'HTTP 404' "$out.err"; then
    rm -f "$out.err"
    return 3
  fi
  cat "$out.err" >&2
  rm -f "$out.err"
  return 2
}

team_checks_read() {
  local repo="${1:-}" sha="${2:-}" deny="${3:-[]}" out="${4:-}" src rc=0
  rm -f "$out"
  src="$out.src"
  team_gh_file "$repo" "$sha" .claude/team.json "$src" 2>"$out.err" || rc=$?
  case "$rc" in
    0) ;;
    3)
      printf '{"declared":false,"checks":[],"allow":[],"derived":[],"env":[],"scripts":[]}\n' >"$out" || return 2
      rm -f "$out.err"
      return 3
      ;;
    *)
      echo "cannot read .claude/team.json from GitHub: $(tr '\n' ' ' <"$out.err")" >&2
      rm -f "$out.err" "$src"
      return 2
      ;;
  esac
  rm -f "$out.err"
  rc=0
  team_checks_parse "$src" "$deny" >"$out.tmp" || rc=$?
  rm -f "$src"
  if [ "$rc" -eq 0 ]; then
    _team_checks_scripts_exist "$repo" "$sha" "$out.tmp" || rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    rm -f "$out.tmp"
    return "$rc"
  fi
  mv "$out.tmp" "$out"
}

_team_script_kind() {
  local repo="$1" sha="$2" path="$3" dir="${3%/*}" listing err="${4:-/dev/null}"
  [ "$dir" != "$path" ] || dir=""
  listing="$(gh api "repos/$repo/contents/$dir?ref=$sha" 2>"$err")" || {
    if grep -q 'HTTP 404' "$err"; then
      echo missing
      return 0
    fi
    return 2
  }
  jq -r --arg p "$path" 'if type == "array" then (.[0:] | map(select(.path == $p)) | .[0].type // "missing") else "missing" end' <<<"$listing"
}

_team_checks_scripts_exist() {
  local repo="$1" sha="$2" parsed="$3" path kind paths errf="$3.err"
  paths="$(jq -r '.scripts[]' "$parsed")" || return 2
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    kind="$(_team_script_kind "$repo" "$sha" "$path" "$errf")" || {
      echo "cannot read $path from GitHub: $(tr '\n' ' ' <"$errf")" >&2
      rm -f "$errf"
      return 2
    }
    if [ "$kind" != file ]; then
      echo "invalid .claude/team.json: $path is not a regular file on the default branch: a rule or check can only run a script that is already committed there" >&2
      rm -f "$errf"
      return 1
    fi
  done <<<"$paths"
  rm -f "$errf"
}

team_protection_missing() {
  local rules="${1:-[]}" classic="${2:-null}"
  printf '%s\n%s\n' "$rules" "$classic" | jq -sr '
    . as [$rules, $classic]
    | def types: if ($rules | type) == "array" then [$rules[] | select(type == "object") | .type] else [] end;
    def ruled($t): any(types[]; . == $t);
    def admins: $classic != null and ($classic.enforce_admins.enabled == true);
    def c_push: admins and $classic.required_pull_request_reviews != null;
    def c_force: admins and ($classic.allow_force_pushes.enabled == false);
    def c_delete: admins and ($classic.allow_deletions.enabled == false);
    (if ruled("pull_request") or ruled("update") or c_push then empty else "direct pushes" end),
    (if ruled("non_fast_forward") or c_force then empty else "force pushes" end),
    (if ruled("deletion") or c_delete then empty else "deletion" end),
    (if $classic != null and (admins | not) then "administrators can bypass the branch protection" else empty end)'
}

_TEAM_DENIALS_PROGRAM='
def redact: gsub("(ghp|gho|ghs|ghu|ghr)_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+|sk-[A-Za-z0-9_-]+|AKIA[A-Z0-9]+|xox[bp]-[A-Za-z0-9-]+"; "[redacted]");
def entry:
  select(type == "object")
  | {tool: ((.tool_name // "unknown") | tostring | gsub("[[:cntrl:]]"; " ")),
     detail: ((.tool_input | if type == "object" then (.command // .file_path // .path // .pattern // "") else "" end)
              | tostring | gsub("[[:cntrl:]]"; " ") | sub("^(\\s*[A-Za-z_][A-Za-z0-9_]*=\\S*\\s+)+"; "") | redact | .[0:300])};
[inputs | fromjson? | (if type == "array" then .[] else . end)
  | select(type == "object" and .type == "result")
  | ((.permission_denials // []) | if type == "array" then .[] else empty end) | entry]
| reduce .[] as $e ([]; if any(.[]; . == $e) then . else . + [$e] end)
| .[0:20]
'

team_denials_parse() {
  local log="${1:-}"
  if [ ! -f "$log" ]; then
    echo '[]'
    return 0
  fi
  awk '/^== .* start/ { buf = ""; next } { buf = buf $0 "\n" } END { printf "%s", buf }' "$log" |
    jq -Rnc "$_TEAM_DENIALS_PROGRAM"
}

team_denials_hint() {
  local denials="${1:-[]}" allowed="${2:-}" deny="${3:-[]}" tool detail rule shown="" rules="" listed
  while IFS=$'\t' read -r tool detail; do
    [ -n "$tool" ] || continue
    detail="$(printf '%s' "$detail" | tr '`' "'")"
    shown="$shown- $tool: \`${detail:-no detail}\`"$'\n'
    [ "$tool" = Bash ] || continue
    while IFS= read -r rule; do
      [ -n "$rule" ] || continue
      case " $allowed " in *" $rule "*) continue ;; esac
      case "$rules" in *"- \`$rule\`"*) continue ;; esac
      rules="$rules- \`$rule\`"$'\n'
    done <<<"$(team_checks_suggest "$detail" "$deny")"
  done <<<"$(jq -r '.[0:10][] | [.tool, .detail] | @tsv' <<<"$denials")"
  [ -n "$shown" ] || return 0
  listed="Denied tool calls:"$'\n'"$shown"
  if [ -n "$rules" ]; then
    printf '%s\nAdd to the "allow" array of `.claude/team.json` on the default branch, through a normal PR:\n%s' "$listed" "$rules"
  else
    printf '%s\nNo allow rule is suggested: the commands match a hard deny, cannot be derived or are already allowed.\n' "$listed"
  fi
}

TEAM_HIDE_FILES='.netrc .git-credentials .npmrc .pypirc .Xauthority'
TEAM_HIDE_DIRS='.docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings'
TEAM_SEATBELT_SCRATCH=""
TEAM_SANDBOX_KIND=""
TEAM_SANDBOX_WHY=""
TEAM_CLAUDE_SANDBOX_WHY=""

team_is_wsl() {
  [ -n "${WSL_DISTRO_NAME:-}${WSL_INTEROP:-}" ]
}

team_realpath() {
  if [ -d "$1" ]; then
    (cd -P "$1" && pwd -P)
  else
    local parent
    parent="$(cd -P "$(dirname "$1")" && pwd -P)" || return 1
    printf '%s/%s' "$parent" "$(basename "$1")"
  fi
}

team_resolve_link() {
  local p="$1" hops=0 target
  while [ -L "$p" ]; do
    hops=$((hops + 1))
    [ "$hops" -le 40 ] || return 1
    target="$(readlink "$p")" || return 1
    case "$target" in
      /*) p="$target" ;;
      *) p="$(dirname "$p")/$target" ;;
    esac
  done
  team_realpath "$p" 2>/dev/null || printf '%s' "$p"
}

team_sbpl_quote() {
  local v="${1//\\/\\\\}"
  printf '%s' "${v//\"/\\\"}"
}

team_seatbelt_deny() {
  printf '(deny file-read* file-write* (%s "%s"))\n' "$1" "$(team_sbpl_quote "$2")"
}

team_seatbelt_hide_path() {
  local path="$1" depth="$2" real item list
  [ "$depth" -le 8 ] || return 1
  real="$(team_resolve_link "$path")" || return 1
  if [ -L "$path" ]; then
    item="$(team_realpath "$path")" || return 1
    team_seatbelt_deny literal "$item"
  fi
  if [ ! -d "$real" ]; then
    team_seatbelt_deny literal "$real"
    return 0
  fi
  team_seatbelt_deny subpath "$real"
  list="$(mktemp "$TEAM_SEATBELT_SCRATCH/links.XXXXXX")" || return 1
  if ! find "$real" -type l -print0 >"$list"; then
    : >"$list"
    return 1
  fi
  while IFS= read -r -d '' item; do
    team_seatbelt_hide_path "$item" $((depth + 1)) || return 1
  done <"$list"
  : >"$list"
}

team_seatbelt_profile() {
  local home="$1" scratch="$2" wt="$3" p real
  shift 3
  TEAM_SEATBELT_SCRATCH="$scratch"
  printf '(version 1)\n(deny default)\n'
  printf '(allow process-exec* process-fork)\n(allow sysctl-read)\n(allow signal (target same-sandbox))\n(allow process-info* (target same-sandbox))\n'
  printf '(allow network*)\n(deny network-outbound (remote unix-socket))\n'
  printf '(allow network-outbound (remote unix-socket (path-literal "/private/var/run/mDNSResponder")))\n'
  printf '(allow mach-lookup (global-name "com.apple.trustd") (global-name "com.apple.trustd.agent"))\n'
  printf '(allow file-read*)\n'
  printf '(deny process-exec* (literal "/bin/launchctl") (literal "/usr/bin/open") (literal "/usr/bin/osascript") (literal "/usr/bin/sandbox-exec"))\n'
  printf '(allow file-write* (literal "/dev/null") (literal "/dev/dtracehelper"))\n'
  real="$(team_realpath "$scratch")" || return 1
  team_seatbelt_deny subpath "$real"
  for p in "$wt" "$@"; do
    real="$(team_realpath "$p")" || return 1
    printf '(allow file-read* file-write* (subpath "%s"))\n' "$(team_sbpl_quote "$real")"
    printf '(allow network-outbound (remote unix-socket (subpath "%s")))\n' "$(team_sbpl_quote "$real")"
  done
  real="$(team_sbpl_quote "$(team_realpath "$wt")")"
  printf '(deny file-write* (subpath "%s/.git") (literal "%s/.git"))\n' "$real" "$real"
  for p in $TEAM_HIDE_DIRS; do
    [ ! -d "$home/$p" ] || team_seatbelt_hide_path "$home/$p" 0 || return 1
  done
  for p in $TEAM_HIDE_FILES; do
    [ ! -e "$home/$p" ] && [ ! -L "$home/$p" ] || team_seatbelt_hide_path "$home/$p" 0 || return 1
  done
}

team_claude_sandbox_probe() {
  [ -n "$TEAM_SANDBOX_KIND" ] || team_sandbox_probe
  TEAM_CLAUDE_SANDBOX_WHY="$TEAM_SANDBOX_WHY"
  case "$TEAM_SANDBOX_KIND" in
    seatbelt) return 0 ;;
    bwrap)
      command -v socat >/dev/null 2>&1 && return 0
      TEAM_CLAUDE_SANDBOX_WHY="socat is not installed, and Claude Code's sandbox needs bubblewrap and socat"
      return 1
      ;;
  esac
  return 1
}

team_bwrap_argv() {
  local wt="$1" home="$2" cache="$3" tmp="$4" scratch="$5" state="$6" d f
  TEAM_BWRAP_ARGV=(--ro-bind / / --dev /dev --proc /proc --unshare-pid --unshare-ipc --die-with-parent --new-session --tmpfs /run)
  for d in /var/run /tmp /var/tmp; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    TEAM_BWRAP_ARGV+=(--tmpfs "$d")
  done
  [ ! -d "$state" ] || TEAM_BWRAP_ARGV+=(--ro-bind "$state" "$state")
  TEAM_BWRAP_ARGV+=(--tmpfs "$scratch")
  for d in $TEAM_HIDE_DIRS; do
    [ ! -d "$HOME/$d" ] || TEAM_BWRAP_ARGV+=(--tmpfs "$HOME/$d")
  done
  for f in $TEAM_HIDE_FILES; do
    [ ! -f "$HOME/$f" ] || TEAM_BWRAP_ARGV+=(--ro-bind /dev/null "$HOME/$f")
  done
  if team_is_wsl && [ -d /mnt ]; then
    case "$wt/" in /mnt/*) ;; *) TEAM_BWRAP_ARGV+=(--tmpfs /mnt) ;; esac
  fi
  for d in "$wt" "$home" "$cache" "$tmp"; do
    [ ! -d "$d" ] || TEAM_BWRAP_ARGV+=(--bind "$d" "$d")
  done
}

team_sandbox_probe() {
  local msg dir
  TEAM_SANDBOX_KIND=none
  TEAM_SANDBOX_WHY=""
  case "$(uname -s)" in
    Linux)
      if ! command -v bwrap >/dev/null 2>&1; then
        TEAM_SANDBOX_WHY="bwrap is not installed"
        return 0
      fi
      dir="$(mktemp -d "${TMPDIR:-/tmp}/team-probe.XXXXXX")" || {
        TEAM_SANDBOX_WHY="cannot create a probe directory"
        return 0
      }
      mkdir "$dir/wt" "$dir/home" "$dir/cache" "$dir/tmp" "$dir/state"
      team_bwrap_argv "$dir/wt" "$dir/home" "$dir/cache" "$dir/tmp" "$dir" "$dir/state"
      if ! msg="$(bwrap "${TEAM_BWRAP_ARGV[@]}" -- true 2>&1)"; then
        rm -rf "$dir"
        TEAM_SANDBOX_WHY="bwrap is not usable: $(printf '%s' "$msg" | tr '\n\r\t' '   ' | cut -c1-200)"
        return 0
      fi
      rm -rf "$dir"
      TEAM_SANDBOX_KIND=bwrap
      ;;
    Darwin)
      if ! command -v sandbox-exec >/dev/null 2>&1; then
        TEAM_SANDBOX_WHY="sandbox-exec is not installed"
        return 0
      fi
      if ! msg="$(sandbox-exec -p '(version 1)(allow default)' /usr/bin/true 2>&1)"; then
        TEAM_SANDBOX_WHY="sandbox-exec is not usable: $(printf '%s' "$msg" | tr '\n\r\t' '   ' | cut -c1-200)"
        return 0
      fi
      TEAM_SANDBOX_KIND=seatbelt
      ;;
    *) TEAM_SANDBOX_WHY="no sandbox is supported on $(uname -s)" ;;
  esac
}

_team_env_match() {
  local name="$1" pat
  shift
  case "$name" in
    PATH | LANG | LANGUAGE | LC_* | TERM | TMPDIR | TZ | USER | LOGNAME | SHELL) return 0 ;;
  esac
  for pat in "$@"; do
    case "$pat" in
      '') ;;
      *'*') case "$name" in "${pat%\*}"*) return 0 ;; esac ;;
      "$name") return 0 ;;
    esac
  done
  return 1
}

team_env_wanted() {
  local name="$1" pats=()
  IFS=' ' read -r -a pats <<<"${2:-}"
  _team_env_match "$name" ${pats[@]+"${pats[@]}"}
}

team_env_collect() {
  local home="${1:-}" name pats=()
  IFS=' ' read -r -a pats <<<"${2:-}"
  TEAM_ENV=()
  for name in $(compgen -e); do
    _team_env_match "$name" ${pats[@]+"${pats[@]}"} || continue
    TEAM_ENV+=("$name=${!name}")
  done
  TEAM_ENV+=("HOME=$home")
}

_team_b64url() {
  openssl base64 -A | tr '+/' '-_' | tr -d '='
}

team_app_jwt() {
  local id="$1" key="$2" dir="$3" now head payload sig
  now="$(date +%s)"
  head="$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | _team_b64url)" || return 1
  payload="$(printf '{"iat":%s,"exp":%s,"iss":"%s"}' "$((now - 60))" "$((now + 540))" "$id" | _team_b64url)" || return 1
  printf '%s.%s' "$head" "$payload" >"$dir/jwt-input" || return 1
  sig="$(printf '%s\n' "$key" | openssl dgst -sha256 -sign /dev/stdin -binary "$dir/jwt-input" 2>/dev/null | _team_b64url)" || return 1
  [ -n "$sig" ] || return 1
  TEAM_APP_JWT="$head.$payload.$sig"
}

_team_app_call() {
  local jwt="$1" url="$2" body="${3:-}" rc=0 raw
  local args=(-sS -m 30 -w '\n%{http_code}' -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' -K -)
  [ -z "$body" ] || args+=(-H 'Content-Type: application/json' --data "$body")
  raw="$(printf 'header = "Authorization: Bearer %s"\n' "$jwt" | curl "${args[@]}" "$url" 2>/dev/null)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    TEAM_APP_WHY="cannot reach api.github.com (curl exit $rc)"
    return 1
  fi
  TEAM_APP_HTTP="${raw##*$'\n'}"
  TEAM_APP_BODY="${raw%$'\n'*}"
}

_team_app_answered() {
  local what="$1" want="$2" msg
  [ "$TEAM_APP_HTTP" = "$want" ] && return 0
  if [ "$TEAM_APP_HTTP" = 401 ]; then
    TEAM_APP_WHY="GitHub rejected the App JWT (check the App ID and key)"
    return 1
  fi
  msg="$(printf '%s' "$TEAM_APP_BODY" | jq -r '.message // empty' 2>/dev/null | tr -cd 'A-Za-z0-9 ,.:()_-' | cut -c1-100)" || msg=""
  [ -z "$msg" ] || team_log "engineer token: GitHub said: $msg"
  TEAM_APP_WHY="GitHub answered HTTP $TEAM_APP_HTTP to $what"
  return 1
}

_team_app_scoped() {
  printf '%s' "$TEAM_APP_BODY" | jq -e --arg n "$1" '
    (.token | type == "string" and length > 0)
    and ([.repositories[]?.name | ascii_downcase] == [$n | ascii_downcase])
    and ((.permissions // {}) | to_entries | all(.[]; . as $e
      | ({"contents": "write", "pull_requests": "write", "issues": "write", "metadata": "read"}[$e.key]) as $max
      | $max != null and ($e.value == $max or $e.value == "read")))' >/dev/null 2>&1
}

_team_app_bot_identity() {
  local slug botid why="cannot resolve the engineer git identity"
  _team_app_call "$TEAM_APP_JWT" "https://api.github.com/app" || { TEAM_APP_WHY="$why: $TEAM_APP_WHY"; return 1; }
  _team_app_answered "the App lookup" 200 || { TEAM_APP_WHY="$why: $TEAM_APP_WHY"; return 1; }
  slug="$(printf '%s' "$TEAM_APP_BODY" | jq -er '.slug | select(type == "string")' 2>/dev/null)" || slug=""
  case "$slug" in '' | *[!a-z0-9-]*) TEAM_APP_WHY="$why: the App has no usable slug"; return 1 ;; esac
  _team_app_call "$TEAM_APP_TOKEN" "https://api.github.com/users/$slug%5Bbot%5D" || { TEAM_APP_WHY="$why: $TEAM_APP_WHY"; return 1; }
  _team_app_answered "the bot user lookup" 200 || { TEAM_APP_WHY="$why: $TEAM_APP_WHY"; return 1; }
  botid="$(printf '%s' "$TEAM_APP_BODY" | jq -er '.id | select(type == "number" and . == floor and . > 0) | tostring' 2>/dev/null)" || botid=""
  case "$botid" in '' | *[!0-9]*) TEAM_APP_WHY="$why: the bot user has no id"; return 1 ;; esac
  TEAM_APP_GIT_NAME="${slug}[bot]"
  TEAM_APP_GIT_EMAIL="${botid}+${slug}[bot]@users.noreply.github.com"
}

_team_app_token() {
  local repo="$1" id="$2" key="$3" dir="$4" want_bot="${5:-}" name inst body
  name="${repo#*/}"
  command -v openssl >/dev/null 2>&1 || { TEAM_APP_WHY="openssl is not installed"; return 1; }
  command -v curl >/dev/null 2>&1 || { TEAM_APP_WHY="curl is not installed"; return 1; }
  team_app_jwt "$id" "$key" "$dir" || { TEAM_APP_WHY="cannot sign the App JWT with the key eng_app_key_command printed"; return 1; }
  _team_app_call "$TEAM_APP_JWT" "https://api.github.com/repos/$repo/installation" || return 1
  if [ "$TEAM_APP_HTTP" = 404 ]; then
    TEAM_APP_WHY="the App is not installed on $repo"
    return 1
  fi
  _team_app_answered "the installation lookup" 200 || return 1
  inst="$(printf '%s' "$TEAM_APP_BODY" | jq -er '.id | select(type == "number") | tostring' 2>/dev/null)" || { TEAM_APP_WHY="the installation answer has no id"; return 1; }
  body="$(jq -nc --arg r "$name" '{repositories: [$r], permissions: {contents: "write", pull_requests: "write", issues: "write"}}')" || return 1
  _team_app_call "$TEAM_APP_JWT" "https://api.github.com/app/installations/$inst/access_tokens" "$body" || return 1
  _team_app_answered "the token request" 201 || return 1
  _team_app_scoped "$name" || { TEAM_APP_WHY="GitHub returned a token that is not scoped to $repo"; return 1; }
  TEAM_APP_TOKEN="$(printf '%s' "$TEAM_APP_BODY" | jq -r '.token')" || return 1
  TEAM_APP_EXPIRES="$(printf '%s' "$TEAM_APP_BODY" | jq -r '.expires_at // ""')" || TEAM_APP_EXPIRES=""
  [ "$want_bot" = bot ] || return 0
  _team_app_bot_identity
}

team_app_token() {
  local rc=0
  TEAM_APP_TOKEN="" TEAM_APP_EXPIRES="" TEAM_APP_GIT_NAME="" TEAM_APP_GIT_EMAIL="" TEAM_APP_WHY="" TEAM_APP_JWT="" TEAM_APP_HTTP="" TEAM_APP_BODY=""
  _team_app_token "$@" || rc=$?
  rm -f "$4/jwt-input"
  TEAM_APP_JWT="" TEAM_APP_BODY=""
  return "$rc"
}

team_app_slug() {
  local id="$1" key="$2" dir="$3" rc=0
  TEAM_APP_SLUG="" TEAM_APP_WHY=""
  command -v openssl >/dev/null 2>&1 || { TEAM_APP_WHY="openssl is not installed"; return 1; }
  command -v curl >/dev/null 2>&1 || { TEAM_APP_WHY="curl is not installed"; return 1; }
  team_app_jwt "$id" "$key" "$dir" || { TEAM_APP_WHY="cannot sign the App JWT with the key eng_app_key_command printed"; rm -f "$dir/jwt-input"; return 1; }
  rm -f "$dir/jwt-input"
  _team_app_call "$TEAM_APP_JWT" "https://api.github.com/app" || rc=1
  TEAM_APP_JWT=""
  [ "$rc" -eq 0 ] || return 1
  _team_app_answered "the App lookup" 200 || return 1
  TEAM_APP_SLUG="$(printf '%s' "$TEAM_APP_BODY" | jq -er '.slug | select(type == "string" and test("^[a-z0-9-]+$"))' 2>/dev/null)" || { TEAM_APP_WHY="the App has no usable slug"; return 1; }
}

team_label_names() {
  printf '%s\n' ready question needs-human claimed:eng epic
}

team_label_spec() {
  case "${1:-}" in
    ready) printf '0e8a16\tBuildable now: the dispatcher takes the oldest first\n' ;;
    question) printf 'fbca04\tA team engineer asked a question and waits for an answer\n' ;;
    needs-human) printf 'd93f0b\tA team run failed or is blocked and needs a person\n' ;;
    claimed:eng) printf '1d76db\tClaimed by the team dispatcher\n' ;;
    role:?*) printf 'c5def5\tRun this issue with the %s role instead of the default engineer\n' "${1#role:}" ;;
    epic) printf '5319e7\tCross-repo work grouped as a checklist of child issues\n' ;;
    *) return 1 ;;
  esac
}

_TEAM_LABELS_TTL_MIN=1440

_team_labels_call() {
  local out="$1"
  shift
  team_gh_timed "${TEAM_LABELS_GH_TIMEOUT:-30}" "$out" "$@"
}

_team_labels_stamp() {
  local dir
  dir="$(team_state_dir)/labels" || return 1
  mkdir -p "$dir" || return 1
  printf '%s/%s.stamp\n' "$dir" "${1//\//__}"
}

_team_labels_fresh() {
  [ -f "$1" ] && [ -n "$(find "$1" -mmin "-$_TEAM_LABELS_TTL_MIN" 2>/dev/null)" ]
}

_team_labels_existing() {
  local repo="$1" tmp="$2" rc=0
  _team_labels_call "$tmp/labels.list" label list -R "$repo" --json name --limit 1000 || rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\t-\t%s\n' "$repo" "$(_team_verify_reason "$tmp/labels.list" "$rc")" >>"$tmp/problems.tsv"
    return 1
  fi
  jq -r 'if type == "array" and length < 1000 and all(.[]; (.name | type) == "string") then .[].name | ascii_downcase else error("unexpected") end' "$tmp/labels.list" >"$tmp/existing" 2>/dev/null || {
    printf '%s\t-\tunreadable or cut-off label list\n' "$repo" >>"$tmp/problems.tsv"
    return 1
  }
}

_team_labels_create() {
  local repo="$1" name="$2" tmp="$3" color description rc=0
  IFS=$'\t' read -r color description < <(team_label_spec "$name") || {
    printf '%s\t%s\tno colour in the label table\n' "$repo" "$name" >>"$tmp/problems.tsv"
    return 1
  }
  _team_labels_call "$tmp/create" label create "$name" -R "$repo" --color "$color" --description "$description" || rc=$?
  [ "$rc" -eq 0 ] && return 0
  printf '%s\t%s\t%s\n' "$repo" "$name" "$(_team_verify_reason "$tmp/create" "$rc")" >>"$tmp/problems.tsv"
  return 1
}

_team_labels_repo() {
  local repo="$1" tmp="$2" stamp name ok=0
  stamp="$(_team_labels_stamp "$repo")" || {
    printf '%s\t-\tcannot create the stamp directory\n' "$repo" >>"$tmp/problems.tsv"
    return 1
  }
  _team_labels_fresh "$stamp" && return 0
  _team_labels_existing "$repo" "$tmp" || return 1
  for name in $(team_label_names); do
    grep -qxF -- "$name" "$tmp/existing" && continue
    _team_labels_create "$repo" "$name" "$tmp" || ok=1
  done
  [ "$ok" -eq 0 ] || return 1
  : >"$stamp" || {
    printf '%s\t-\tcannot write the stamp\n' "$repo" >>"$tmp/problems.tsv"
    return 1
  }
}

_team_labels_worker() {
  local repo="$1" dir="$2" n="$3"
  mkdir -p "$dir/w/$n" || return 1
  : >"$dir/w/$n/problems.tsv"
  _team_labels_repo "$repo" "$dir/w/$n" || :
}

_team_labels_run_all() {
  local dir="$1" repo n=0 pids=""
  while IFS= read -r repo; do
    [ -n "$repo" ] || continue
    n=$((n + 1))
    _team_labels_worker "$repo" "$dir" "$n" 2>>"$dir/worker.err" &
    pids="$pids $!"
    if [ $((n % 10)) -eq 0 ]; then
      _team_verify_wait "$pids"
      pids=""
    fi
  done
  _team_verify_wait "$pids"
}

_team_labels_deadline() {
  local own=$(($(date +%s) + ${TEAM_LABELS_BUDGET:-5}))
  if [ -z "${TEAM_DEADLINE:-}" ] || [ "$own" -lt "$TEAM_DEADLINE" ]; then TEAM_DEADLINE="$own"; fi
}

team_labels_ensure() {
  local dir="${1:-}" repos f TEAM_DEADLINE="${TEAM_DEADLINE:-}"
  _team_need_cfg || return 2
  if [ -z "$dir" ]; then
    echo "team: labels: usage: team_labels_ensure <scratch-dir>" >&2
    return 2
  fi
  mkdir -p "$dir/w" || return 2
  : >"$dir/failed.tsv"
  : >"$dir/problems.tsv"
  : >"$dir/worker.err"
  _team_labels_deadline
  repos="$(TEAM_VERIFY_GH_TIMEOUT="${TEAM_LABELS_GH_TIMEOUT:-30}" _team_verify_scope_repos "$dir")" || return 2
  awk -F'\t' '{ print $1 "\t-\t" $3 }' "$dir/failed.tsv" >>"$dir/problems.tsv"
  _team_labels_run_all "$dir" <<<"$repos"
  for f in "$dir"/w/*/problems.tsv; do
    [ -f "$f" ] || continue
    cat "$f" >>"$dir/problems.tsv"
  done
  cat "$dir/worker.err" >&2
  cat "$dir/problems.tsv"
  [ ! -s "$dir/problems.tsv" ]
}

_TEAM_KNOWLEDGE_HOPS=40
_TEAM_KNOWLEDGE_MAX_K=50
_TK_REASON=""
_TK_URL=""
_TK_SID=""

_team_knowledge_fail() {
  echo "team: knowledge: $*" >&2
  return 1
}

_team_knowledge_step() {
  local target="$1"
  _TK_HOPS=$((_TK_HOPS + 1))
  if [ "$_TK_HOPS" -gt "$_TEAM_KNOWLEDGE_HOPS" ]; then
    _team_knowledge_fail "too many symlinks resolving $_TK_ORIGIN"
    return
  fi
  case "$target" in
    /*) _TK_CUR="/" ;;
  esac
  _TK_REST="$target${_TK_REST:+/$_TK_REST}"
}

_team_knowledge_visit() {
  local comp="$1" cand target
  case "$comp" in
    "" | .) return 0 ;;
    ..)
      _TK_CUR="${_TK_CUR%/*}"
      [ -n "$_TK_CUR" ] || _TK_CUR="/"
      return 0
      ;;
  esac
  cand="${_TK_CUR%/}/$comp"
  if [ ! -L "$cand" ]; then
    _TK_CUR="$cand"
    return 0
  fi
  target="$(readlink "$cand")" || {
    _team_knowledge_fail "cannot read the symlink $cand"
    return
  }
  _team_knowledge_step "$target"
}

team_knowledge_canon() {
  local comp
  _TK_ORIGIN="${1:-}"
  case "$_TK_ORIGIN" in
    /*) ;;
    *)
      _team_knowledge_fail "path is not absolute: '$_TK_ORIGIN'"
      return
      ;;
  esac
  _TK_CUR="/"
  _TK_REST="$_TK_ORIGIN"
  _TK_HOPS=0
  while [ -n "$_TK_REST" ]; do
    comp="${_TK_REST%%/*}"
    if [ "$comp" = "$_TK_REST" ]; then _TK_REST=""; else _TK_REST="${_TK_REST#*/}"; fi
    _team_knowledge_visit "$comp" || return 1
  done
  printf '%s\n' "$_TK_CUR"
}

_team_knowledge_roots() {
  local key="$1" entry canon
  while IFS= read -r entry; do
    canon="$(team_knowledge_canon "$(team_expand_path "$entry")")" || return 1
    printf '%s\n' "$canon"
  done < <(team_cfg ".knowledge.${key}[]")
}

_team_knowledge_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

_team_knowledge_protected() {
  local canon="$1" claude cfgfile low
  claude="$(team_knowledge_canon "$HOME/.claude")" || return 1
  cfgfile="$(team_knowledge_canon "$TEAM_CONFIG_DIR/config.json")" || return 1
  low="$(_team_knowledge_lower "$canon")"
  claude="$(_team_knowledge_lower "$claude")"
  cfgfile="$(_team_knowledge_lower "$cfgfile")"
  case "$low/" in
    "$claude"/* | */.git/*)
      _team_knowledge_fail "$canon is a protected path (settings, hooks and agents, or a .git directory)"
      return
      ;;
  esac
  if [ "$low" = "$cfgfile" ]; then
    _team_knowledge_fail "$canon is the team config, which sets the write scope"
    return
  fi
}

team_knowledge_scratch_dir() {
  printf '%s/chief-scratch\n' "$(team_state_path)"
}

team_knowledge_is_scratch() {
  local canon scratch
  canon="$(team_knowledge_canon "${1:-}")" || return 1
  scratch="$(team_knowledge_canon "$(team_knowledge_scratch_dir)")" || return 1
  case "$canon/" in "$scratch"/*) return 0 ;; esac
  return 1
}

_team_knowledge_in_scope() {
  local canon="$1" staging root
  team_knowledge_is_scratch "$canon" && return 0
  staging="$(team_cfg .knowledge.staging_file)" || return 2
  if [ -n "$staging" ]; then
    staging="$(team_knowledge_canon "$(team_expand_path "$staging")")" || return 2
    [ "$canon" != "$staging" ] || return 0
  fi
  while IFS= read -r root; do
    case "$canon/" in "$root"/*) return 0 ;; esac
  done < <(_team_knowledge_roots write_paths)
  _team_knowledge_fail "$canon is outside knowledge.write_paths, is not knowledge.staging_file and is not in the chief scratch dir"
}

team_knowledge_write_ok() {
  local path="${1:-}" canon
  _team_need_cfg || return 2
  if [ -z "$path" ]; then
    _team_knowledge_fail "empty path"
    return
  fi
  canon="$(team_knowledge_canon "$path")" || return 1
  _team_knowledge_protected "$canon" || return 1
  _team_knowledge_in_scope "$canon"
}

team_knowledge_after_write() {
  local cmd
  _team_need_cfg || return 2
  cmd="$(team_cfg .knowledge.after_write)" || return 2
  [ -n "$cmd" ] || return 0
  bash -c "$cmd" team-knowledge-after-write "$@" 2>&1 </dev/null
}

_team_knowledge_endpoint() {
  local name="$1" file entry verdict
  file="${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json"
  if [ ! -r "$file" ]; then
    _TK_REASON="cannot read $file"
    return 1
  fi
  entry="$(jq -c --arg n "$name" '.mcpServers[$n] // empty' "$file" 2>/dev/null)" || {
    _TK_REASON="$file is not valid JSON"
    return 1
  }
  if [ -z "$entry" ]; then
    _TK_REASON="no MCP server named $name in $file"
    return 1
  fi
  verdict="$(jq -r 'if (.type // "http") != "http" then "ERR\tis not an HTTP server (type " + .type + ")"
    elif ((.headers // {}) | length) > 0 then "ERR\tsends headers, which team-knowledge does not support"
    elif (.url | type) != "string" or (.url | test("^https?://[^ ]+$") | not) then "ERR\thas no http(s) url"
    else "OK\t" + .url end' <<<"$entry")" || {
    _TK_REASON="unreadable entry for $name"
    return 1
  }
  _TK_URL="${verdict#*$'\t'}"
  [ "${verdict%%$'\t'*}" = OK ] && return 0
  _TK_REASON="$name $_TK_URL"
  return 1
}

_team_knowledge_post() {
  local url="$1" body="$2" sid="$3" limit="$4" code rc=0
  local args=(-sS -m "$limit" -o "$_TK_DIR/body" -D "$_TK_DIR/head" -w '%{http_code}' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream')
  [ -z "$sid" ] || args+=(-H "Mcp-Session-Id: $sid")
  code="$(curl "${args[@]}" -d "$body" "$url" 2>"$_TK_DIR/curl.err")" || rc=$?
  case "$rc" in
    0) ;;
    28)
      _TK_REASON="timed out after ${limit}s ($url)"
      return 1
      ;;
    *)
      _TK_REASON="cannot reach $url (curl exit $rc: $(head -n 1 "$_TK_DIR/curl.err" | cut -c1-120))"
      return 1
      ;;
  esac
  case "$code" in 2??) return 0 ;; esac
  _TK_REASON="HTTP $code from $url"
  return 1
}

_team_knowledge_open() {
  local limit="$1" init
  init='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"team-knowledge","version":"1"}}}'
  _team_knowledge_post "$_TK_URL" "$init" "" "$limit" || return 1
  _TK_SID="$(grep -i '^mcp-session-id:' "$_TK_DIR/head" | tail -n 1 | tr -d '\r' | sed 's/^[^:]*: *//')" || _TK_SID=""
}

_team_knowledge_notify() {
  _team_knowledge_post "$_TK_URL" '{"jsonrpc":"2.0","method":"notifications/initialized"}' "$_TK_SID" "$1"
}

_team_knowledge_json_body() {
  case "$(head -c 1 "$_TK_DIR/body")" in
    "{") cat "$_TK_DIR/body" ;;
    *) awk '/^data:/ { sub(/^data: ?/, ""); last = $0 } END { print last }' "$_TK_DIR/body" ;;
  esac
}

_team_knowledge_call() {
  local query="$1" k="$2" limit="$3" req parsed
  req="$(jq -nc --arg q "$query" --argjson k "$k" '{jsonrpc:"2.0",id:2,method:"tools/call",params:{name:"search",arguments:{query:$q,top_n:$k}}}')" || {
    _TK_REASON="cannot build the search request"
    return 1
  }
  _team_knowledge_post "$_TK_URL" "$req" "$_TK_SID" "$limit" || return 1
  parsed="$(_team_knowledge_json_body | jq -r '
    ([.result | .. | objects | select(.type? == "text") | .text] | join("\n")) as $t
    | if .error != null then "ERR\n" + (.error.message // "JSON-RPC error")
      elif (.result.isError // false) then "ERR\n" + $t
      elif $t == "" then "ERR\nanswered with no text"
      else "OK\n" + $t end' 2>/dev/null)" || {
    _TK_REASON="unreadable answer from $_TK_URL"
    return 1
  }
  if [ "${parsed%%$'\n'*}" != OK ]; then
    _TK_REASON="${parsed#*$'\n'}"
    return 1
  fi
  printf '%s\n' "${parsed#*$'\n'}" >"$_TK_DIR/answer" || {
    _TK_REASON="cannot write the answer to $_TK_DIR"
    return 1
  }
}

_team_knowledge_mcp() {
  local name="$1" query="$2" k="$3" limit="${TEAM_KNOWLEDGE_TIMEOUT:-15}"
  _team_knowledge_endpoint "$name" || return 1
  _team_knowledge_open "$limit" || return 1
  _team_knowledge_notify "$limit" || return 1
  _team_knowledge_call "$query" "$k" "$limit"
}

team_knowledge_probe() {
  local name rc=0 limit
  _team_need_cfg || return 2
  name="$(team_cfg .knowledge.search_mcp)" || return 2
  if [ -z "$name" ]; then
    echo "search_mcp is not set" >&2
    return 1
  fi
  limit="$(_team_deadline_limit "${TEAM_KNOWLEDGE_PROBE_TIMEOUT:-2}")" || return 3
  _TK_DIR="$(mktemp -d)" || return 2
  { _team_knowledge_endpoint "$name" && _team_knowledge_open "$limit"; } || rc=$?
  [ "$rc" -eq 0 ] || echo "$_TK_REASON" >&2
  rm -rf "$_TK_DIR"
  return "$rc"
}

_team_knowledge_grep() {
  local query="$1" k="$2" entry rc=0 word
  local args=(-rIFin -m 3 --exclude-dir=.git) roots=()
  set -f
  for word in $query; do args+=(-e "$word"); done
  set +f
  while IFS= read -r entry; do
    roots+=("$(team_expand_path "$entry")")
  done < <(team_cfg '.knowledge.read_paths[]')
  [ "${#roots[@]}" -gt 0 ] || return 3
  grep "${args[@]}" -- "${roots[@]}" >"$_TK_DIR/hits" 2>"$_TK_DIR/grep.err" || rc=$?
  sed -E 's/^([^:]*:[0-9]+:)/\1 /' "$_TK_DIR/hits" | cut -c1-300 | awk -v k="$k" 'NR <= k' >"$_TK_DIR/answer"
  [ "$rc" -lt 2 ] || echo "grep: $(head -n 1 "$_TK_DIR/grep.err" | cut -c1-200)" >>"$_TK_DIR/notes"
  return 0
}

_team_knowledge_cap() {
  local max="${TEAM_KNOWLEDGE_MAX_BYTES:-6000}" size
  size="$(wc -c <"$1" | tr -d ' ')"
  if [ "$size" -le "$max" ]; then
    cat "$1"
    return 0
  fi
  head -c "$max" "$1"
  printf '\n[truncated at %s bytes]\n' "$max"
}

_team_knowledge_emit() {
  local source="$1" query="$2"
  {
    printf 'source: %s\n' "$source"
    [ ! -s "$_TK_DIR/notes" ] || cat "$_TK_DIR/notes"
    if [ -s "$_TK_DIR/answer" ]; then cat "$_TK_DIR/answer"; else printf 'no results for "%s"\n' "$query"; fi
  } >"$_TK_DIR/out"
  _team_knowledge_cap "$_TK_DIR/out"
}

_team_knowledge_search_in() {
  local query="$1" k="$2" name grc=0
  : >"$_TK_DIR/notes"
  : >"$_TK_DIR/answer"
  name="$(team_cfg .knowledge.search_mcp)" || return 2
  if [ -z "$name" ]; then
    _TK_REASON="not configured"
  elif _team_knowledge_mcp "$name" "$query" "$k"; then
    _team_knowledge_emit "mcp:$name" "$query"
    return
  fi
  printf 'mcp: %s\n' "$_TK_REASON" >"$_TK_DIR/notes"
  _team_knowledge_grep "$query" "$k" || grc=$?
  if [ "$grc" -ne 0 ]; then
    _team_knowledge_fail "no search source: mcp: $_TK_REASON; knowledge.read_paths is empty"
    return 1
  fi
  _team_knowledge_emit grep "$query"
}

_team_knowledge_trim() {
  local text="$1"
  text="${text#"${text%%[![:space:]]*}"}"
  printf '%s' "${text%"${text##*[![:space:]]}"}"
}

_team_knowledge_k() {
  local k="${1:-8}"
  case "$k" in
    '' | *[!0-9]*) k=8 ;;
    ??????*) k="$_TEAM_KNOWLEDGE_MAX_K" ;;
    *) k=$((10#$k)) ;;
  esac
  [ "$k" -ge 1 ] || k=8
  [ "$k" -le "$_TEAM_KNOWLEDGE_MAX_K" ] || k="$_TEAM_KNOWLEDGE_MAX_K"
  printf '%s\n' "$k"
}

team_knowledge_search() {
  local query k rc=0
  _team_need_cfg || return 2
  query="$(_team_knowledge_trim "${1:-}")"
  if [ -z "$query" ]; then
    echo "team: knowledge: usage: team_knowledge_search <query> [k]; the query is empty" >&2
    return 2
  fi
  k="$(_team_knowledge_k "${2:-8}")"
  _TK_REASON=""
  _TK_DIR="$(mktemp -d)" || return 2
  _team_knowledge_search_in "$query" "$k" || rc=$?
  rm -rf "$_TK_DIR"
  return "$rc"
}

_team_knowledge_search_state() {
  local name reason rc=0
  name="$(team_cfg .knowledge.search_mcp)" || return 2
  if [ -z "$name" ]; then
    echo "search: not configured (team-knowledge search greps read_paths)"
    return 0
  fi
  reason="$(team_knowledge_probe 2>&1)" || rc=$?
  case "$rc" in
    0) echo "search: $name answers" ;;
    3) echo "search: $name not checked this run (time budget spent)" ;;
    *) echo "search: $name not reachable ($reason); team-knowledge search falls back to grep over read_paths" ;;
  esac
}

team_knowledge_status() {
  local key entry label staging
  _team_need_cfg || return 2
  for key in read_paths write_paths; do
    label="${key%_paths}"
    while IFS= read -r entry; do
      printf '%s: %s\n' "$label" "$(team_expand_path "$entry")"
    done < <(team_cfg ".knowledge.${key}[]")
  done
  [ "$(team_cfg '.knowledge.write_paths | length')" -gt 0 ] || echo "write: none (the write guard denies every chief edit)"
  staging="$(team_cfg .knowledge.staging_file)" || return 2
  [ -z "$staging" ] || echo "staging file: $(team_expand_path "$staging")"
  echo "scratch: $(team_knowledge_scratch_dir)"
  if [ -n "$(team_cfg .knowledge.after_write)" ]; then echo "after_write: set"; else echo "after_write: not set"; fi
  _team_knowledge_search_state
}

_TB_TAB="$(printf '\t')"

_team_bash_fail() {
  echo "team: knowledge: $*" >&2
  return 1
}

_team_bash_push() {
  [ "$_TB_HAVE" = 1 ] || [ -n "$_TB_WORD" ] || return 0
  TB_WORDS[${#TB_WORDS[@]}]="$_TB_WORD"
  _TB_WORD=""
  _TB_HAVE=0
}

_team_bash_tilde() {
  local next="${_TB_CMD:$_TB_I:1}"
  if [ -n "$_TB_WORD" ] || [ "$_TB_HAVE" = 1 ]; then
    _TB_WORD="$_TB_WORD~"
    return 0
  fi
  case "$next" in
    "" | " " | "/")
      _TB_WORD="$HOME"
      _TB_HAVE=1
      ;;
    *) _team_bash_fail "'~$next...' is not allowed; write the path in full" ;;
  esac
}

_team_bash_plain() {
  case "$1" in
    " ") _team_bash_push ;;
    "'")
      _TB_QUOTE="'"
      _TB_HAVE=1
      ;;
    '"')
      _TB_QUOTE='"'
      _TB_HAVE=1
      ;;
    "~") _team_bash_tilde ;;
    ";" | "&" | "|" | "<" | ">" | "(" | ")" | "{" | "}" | "$" | '`' | "\\" | "*" | "?" | "[" | "]" | "#" | "!")
      _team_bash_fail "the shell character '$1' is not allowed outside single quotes (one plain command per call)"
      ;;
    *) _TB_WORD="$_TB_WORD$1" ;;
  esac
}

_team_bash_double() {
  case "$1" in
    '"') _TB_QUOTE="" ;;
    '$' | '`' | "\\") _team_bash_fail "'$1' is not allowed inside double quotes; use single quotes" ;;
    *) _TB_WORD="$_TB_WORD$1" ;;
  esac
}

_team_bash_split() {
  local ch
  _TB_CMD="$1"
  _TB_I=0
  _TB_WORD=""
  _TB_HAVE=0
  _TB_QUOTE=""
  TB_WORDS=()
  case "$_TB_CMD" in
    *[[:cntrl:]]*)
      _team_bash_fail "newlines and control characters are not allowed"
      return
      ;;
  esac
  while [ "$_TB_I" -lt "${#_TB_CMD}" ]; do
    ch="${_TB_CMD:$_TB_I:1}"
    _TB_I=$((_TB_I + 1))
    case "$_TB_QUOTE" in
      "'")
        if [ "$ch" = "'" ]; then _TB_QUOTE=""; else _TB_WORD="$_TB_WORD$ch"; fi
        ;;
      '"') _team_bash_double "$ch" || return 1 ;;
      *) _team_bash_plain "$ch" || return 1 ;;
    esac
  done
  [ -z "$_TB_QUOTE" ] || _team_bash_fail "unterminated quote" || return 1
  _team_bash_push
}

_team_bash_scope_path() {
  local out
  out="$(team_knowledge_write_ok "$1" 2>&1)" && return 0
  _team_bash_fail "a body file must be inside knowledge.write_paths, the staging file or the chief scratch dir: ${out#team: knowledge: }"
}

_team_bash_gh_repo() {
  local rc=0 err=""
  [ "$_TB_GH_SCOPED" = 1 ] || return 0
  _TB_GH_REPO=1
  [[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || rc=1
  case "$1" in *.[Gg][Ii][Tt]) rc=1 ;; esac
  [ "$rc" -ne 0 ] || err="$(team_repo_allowed_local "$1" 2>&1)" || rc=$?
  [ "$rc" -ne 0 ] || return 0
  _team_bash_fail "gh -R $1 is not a repo the chief may write to or search: it must be one plain owner/repo matching allow_repos and not in deny_repos, the engine repo or the private config repo${err:+ ($err)}"
}

_team_bash_gh_label() {
  local label
  case "$1" in
    *'"'*)
      _team_bash_fail "a label value with a double quote is not allowed: gh reads it as CSV, so a quote can hide a label name"
      return
      ;;
  esac
  while IFS= read -r label; do
    case "$(printf '%s' "$label" | tr '[:upper:]' '[:lower:]')" in
      reviewed) _team_bash_fail "the REVIEWED label is applied by the review check or the owner, never by the chief" || return 1 ;;
    esac
  done <<<"${1//,/$'\n'}"
}

_team_bash_gh_words() {
  local pair="$1" i w lower
  for ((i = 3; i < ${#TB_WORDS[@]}; i++)); do
    w="${TB_WORDS[$i]}"
    lower="$(printf '%s' "$w" | tr '[:upper:]' '[:lower:]')"
    [ "$w" != -- ] || _team_bash_fail "gh $pair takes no '--': flags after it are read as search words or arguments, so -R would not bind" || return 1
    case "$pair" in
      "issue comment" | "issue edit")
        case "$lower" in
          *://* | *github.com*) _team_bash_fail "gh $pair takes no URL, '$w': an issue URL names its own repo and overrides -R, so put links in the --body-file" || return 1 ;;
        esac
        ;;
      "search issues" | "search code")
        case "$lower" in
          --owner | --owner=*) _team_bash_fail "gh $pair takes no --owner: it adds a user: qualifier that widens the search past -R" || return 1 ;;
          or | "or "* | *" or "* | *" or" | *'('* | *')'*) _team_bash_fail "gh $pair takes no OR or parentheses, '$w': a boolean query can widen the search past -R" || return 1 ;;
          *repo:* | *org:* | *user:*) _team_bash_fail "gh $pair takes no repo:, org: or user: qualifier, '$w': -R is the only repo it may name" || return 1 ;;
        esac
        ;;
    esac
  done
}

_team_bash_gh_flags() {
  local i="$1" w
  while [ "$i" -lt "${#TB_WORDS[@]}" ]; do
    w="${TB_WORDS[$i]}"
    i=$((i + 1))
    case "$w" in
      -R | --repo | --add-label | --label | -l)
        [ "$i" -lt "${#TB_WORDS[@]}" ] || _team_bash_fail "$w needs a value" || return 1
        case "$w" in
          -R | --repo) _team_bash_gh_repo "${TB_WORDS[$i]}" || return 1 ;;
          *) _team_bash_gh_label "${TB_WORDS[$i]}" || return 1 ;;
        esac
        i=$((i + 1))
        ;;
      --repo=*) _team_bash_gh_repo "${w#--repo=}" || return 1 ;;
      --add-label=* | --label=*) _team_bash_gh_label "${w#*=}" || return 1 ;;
      --body-file | -F)
        [ "$i" -lt "${#TB_WORDS[@]}" ] || _team_bash_fail "$w needs a file" || return 1
        _team_bash_scope_path "${TB_WORDS[$i]}" || return 1
        i=$((i + 1))
        ;;
      --body-file=*) _team_bash_scope_path "${w#--body-file=}" || return 1 ;;
      --recover | --recover=* | --editor | --editor=* | -e | --web | -w | --input | --input=*)
        _team_bash_fail "gh $w is not allowed"
        return
        ;;
      --* | -?) ;;
      -*)
        _team_bash_fail "write short flags separately (-R repo), not '$w'"
        return
        ;;
    esac
  done
}

_team_bash_gh_api_endpoint() {
  case "$1" in
    *..* | *[[:space:]]* | -*) ;;
    repos/*/*)
      if [ -z "$_TB_API_ENDPOINT" ]; then
        _TB_API_ENDPOINT="$1"
        return 0
      fi
      ;;
  esac
  _team_bash_fail "gh api takes one repos/<owner>/<repo>/... endpoint, got '$1'"
}

_team_bash_gh_api_header() {
  case "$1" in
    [Aa]ccept:*) return 0 ;;
  esac
  _team_bash_fail "gh api allows only an Accept header, not '$1'"
}

_team_bash_gh_api_method() {
  case "$1" in
    GET | get) return 0 ;;
  esac
  _team_bash_fail "gh api is read-only for the chief: -X/--method must be GET, not '$1'"
}

_team_bash_gh_api() {
  local i=2 w
  _TB_API_ENDPOINT=""
  while [ "$i" -lt "${#TB_WORDS[@]}" ]; do
    w="${TB_WORDS[$i]}"
    i=$((i + 1))
    case "$w" in
      --paginate | --slurp | --verbose | -i | --include | --silent) ;;
      --jq | -q | -t | --template | --cache | -H | --header | -X | --method)
        [ "$i" -lt "${#TB_WORDS[@]}" ] || _team_bash_fail "$w needs a value" || return 1
        case "$w" in
          -H | --header) _team_bash_gh_api_header "${TB_WORDS[$i]}" || return 1 ;;
          -X | --method) _team_bash_gh_api_method "${TB_WORDS[$i]}" || return 1 ;;
        esac
        i=$((i + 1))
        ;;
      --jq=* | --template=* | --cache=*) ;;
      --method=*) _team_bash_gh_api_method "${w#--method=}" || return 1 ;;
      -*)
        _team_bash_fail "gh api $w is not allowed: the chief may only GET (no fields, input, other hosts or write methods)"
        return 1
        ;;
      *) _team_bash_gh_api_endpoint "$w" || return 1 ;;
    esac
  done
  [ -n "$_TB_API_ENDPOINT" ] || _team_bash_fail "gh api needs a repos/<owner>/<repo>/... endpoint"
}

_team_bash_gh() {
  local pair="${TB_WORDS[1]:-} ${TB_WORDS[2]:-}"
  case "$pair" in
    "issue create" | "issue view" | "issue comment" | "issue edit" | "issue list" | "pr view" | "pr list" | "search issues" | "search code") ;;
    "api "*)
      _team_bash_gh_api
      return
      ;;
    *)
      _team_bash_fail "gh $pair is not allowed: the chief may run gh issue create|view|comment|edit|list, gh search issues|code, gh pr view|list and gh api GET reads of repos/<owner>/<repo>/..."
      return
      ;;
  esac
  _TB_GH_REPO=0
  _TB_GH_SCOPED=0
  case "$pair" in
    "issue create" | "issue comment" | "issue edit" | "search issues" | "search code") _TB_GH_SCOPED=1 ;;
  esac
  _team_bash_gh_flags 3 || return 1
  [ "$_TB_GH_SCOPED" = 0 ] || _team_bash_gh_words "$pair" || return 1
  [ "$_TB_GH_SCOPED" = 0 ] || [ "$_TB_GH_REPO" = 1 ] || _team_bash_fail "gh $pair needs -R <owner/repo> so the target repo can be checked"
}

_TB_GIT_DENIED_LONG="--output --ext-diff --textconv --open-files-in-pager"

_team_bash_git_flag_denied() {
  local name="${1#--}" denied
  name="${name%%=*}"
  [ -n "$name" ] || return 1
  for denied in $_TB_GIT_DENIED_LONG; do
    case "$denied" in "--$name"*) return 0 ;; esac
  done
  return 1
}

_team_bash_git() {
  local i=2 sub="${TB_WORDS[1]:-}" word
  case "$sub" in
    status | log | show | diff | rev-parse | ls-files | ls-tree | describe | shortlog) ;;
    *)
      _team_bash_fail "git ${sub:-} is not allowed: the chief may run git status, log, show, diff, rev-parse, ls-files, ls-tree, describe and shortlog"
      return
      ;;
  esac
  while [ "$i" -lt "${#TB_WORDS[@]}" ]; do
    word="${TB_WORDS[$i]}"
    case "$word" in
      --*)
        _team_bash_git_flag_denied "$word" && {
          _team_bash_fail "git $word is not allowed: it, or an abbreviation of it, writes files or runs programs"
          return
        }
        ;;
    esac
    i=$((i + 1))
  done
}

_team_bash_status() {
  local i=1
  while [ "$i" -lt "${#TB_WORDS[@]}" ]; do
    case "${TB_WORDS[$i]}" in
      --json | --all | --coverage) ;;
      *)
        _team_bash_fail "team-status takes only --json, --all and --coverage"
        return
        ;;
    esac
    i=$((i + 1))
  done
}

_team_bash_security() {
  local n="${#TB_WORDS[@]}"
  local i=1 repo_re='^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
  [ "${TB_WORDS[1]:-}" != --detach ] || i=2
  { [ "$n" -eq "$i" ] || { [ "$n" -eq "$((i + 1))" ] && grep -Eq "$repo_re" <<<"${TB_WORDS[$i]}"; }; } ||
    _team_bash_fail "team-security takes an optional --detach and an optional owner/repo"
}

_team_bash_knowledge() {
  local n="${#TB_WORDS[@]}"
  case "${TB_WORDS[1]:-}" in
    status | --help | -h) [ "$n" -eq 2 ] ;;
    search) [ "$n" -ge 3 ] && [ "$n" -le 4 ] && case "${TB_WORDS[3]:-0}" in *[!0-9]*) false ;; esac ;;
    *) false ;;
  esac || _team_bash_fail "team-knowledge takes search <query> [k] or status"
}

team_knowledge_bash_ok() {
  _team_need_cfg || return 2
  _team_bash_split "${1:-}" || return 1
  if [ "${#TB_WORDS[@]}" -eq 0 ]; then
    _team_bash_fail "empty command"
    return
  fi
  case "${TB_WORDS[0]}" in
    gh) _team_bash_gh ;;
    git) _team_bash_git ;;
    team-status) _team_bash_status ;;
    team-knowledge) _team_bash_knowledge ;;
    team-security) _team_bash_security ;;
    team-mechanic) team_mechanic_chief_ok "${1:-}" ;;
    *) _team_bash_fail "'${TB_WORDS[0]}' is not on the chief's command list (gh, git, team-status, team-knowledge, team-security, team-mechanic)" ;;
  esac
}

_TEAM_MECHANIC_REPAIR_DIRS="bin claude/agents docs openspec/changes tests changelog.d"
_TEAM_MECHANIC_REPAIR_FILES="TODO.md"

_team_mechanic_fail() {
  echo "team: role: $*" >&2
  return 1
}

_team_mechanic_root() {
  local root="${DNW_MECHANIC_ROOT:-}"
  case "$root" in
    /*) team_knowledge_canon "$root" ;;
    *) _team_mechanic_fail "DNW_MECHANIC_ROOT is not set to an absolute path, so the scope cannot be read" ;;
  esac
}

_team_mechanic_io() {
  local io="${DNW_MECHANIC_IO:-}"
  case "$io" in
    /*) team_knowledge_canon "$io" ;;
    *) _team_mechanic_fail "DNW_MECHANIC_IO is not set to an absolute path, so the run directory cannot be read" ;;
  esac
}

team_mechanic_read_ok() {
  local path="${1:-}" root canon io
  [ -n "$path" ] || _team_mechanic_fail "empty path" || return 1
  root="$(_team_mechanic_root)" || return 1
  canon="$(team_knowledge_canon "$path" 2>&1)" || {
    _team_mechanic_fail "${canon#team: knowledge: }"
    return 1
  }
  case "$canon/" in "$root"/*) return 0 ;; esac
  io="$(_team_mechanic_io)" || return 1
  case "$canon/" in "$io"/*) return 0 ;; esac
  _team_mechanic_fail "$canon is outside the worktree $root and its run directory $io"
}

_team_mechanic_build_ok() {
  local canon="$1" root="$2" role="${DNW_MECHANIC_ROLE:-}"
  printf '%s' "$role" | grep -Eq '^[a-z][a-z0-9-]{0,29}$' || {
    _team_mechanic_fail "DNW_MECHANIC_ROLE is not a role name, so build writes are refused"
    return 1
  }
  case "$canon" in
    "$root/claude/agents/$role.md" | "$root/examples/team/roles/$role.json") return 0 ;;
    "$root/openspec/changes/feat-$role-role"/*) return 0 ;;
    "$root/tests"/* | "$root/docs"/*)
      git -C "$root" ls-files --error-unmatch -- "${canon#"$root"/}" >/dev/null 2>&1 || return 0
      _team_mechanic_fail "$canon is an existing file; build may only add files under tests/ and docs/"
      return 1
      ;;
  esac
  _team_mechanic_fail "$canon is outside the mechanic's build scope: claude/agents/$role.md, examples/team/roles/$role.json, openspec/changes/feat-$role-role/, and new files under tests/ and docs/"
}

_TEAM_MECHANIC_PROTECTED_FILES="claude/agents/mechanic.md bin/team-mechanic bin/team-lib.sh"

team_mechanic_protected() {
  local rel="$1" file
  for file in $_TEAM_MECHANIC_PROTECTED_FILES; do
    [ "$rel" != "$file" ] || return 0
  done
  return 1
}

_team_mechanic_repair_ok() {
  local canon="$1" root="$2" dir file
  for file in $_TEAM_MECHANIC_PROTECTED_FILES; do
    if [ "$canon" = "$root/$file" ]; then
      _team_mechanic_fail "$canon holds the mechanic's own guard; only the owner edits it, report it as outside"
      return 1
    fi
  done
  for dir in $_TEAM_MECHANIC_REPAIR_DIRS; do
    case "$canon" in "$root/$dir"/*) return 0 ;; esac
  done
  for file in $_TEAM_MECHANIC_REPAIR_FILES; do
    [ "$canon" != "$root/$file" ] || return 0
  done
  _team_mechanic_fail "$canon is outside the mechanic's repair write scope ($_TEAM_MECHANIC_REPAIR_DIRS $_TEAM_MECHANIC_REPAIR_FILES under $root)"
}

_team_mechanic_in_scope() {
  local canon="$1" root="$2" io name
  io="$(_team_mechanic_io)" || return 1
  for name in pr-body.md result.json; do
    [ "$canon" != "$io/$name" ] || return 0
  done
  if [ "$canon" = "$io/diagnosis.md" ] && [ "${DNW_MECHANIC_MODE:-build}" = repair ]; then return 0; fi
  case "${DNW_MECHANIC_MODE:-build}" in
    build) _team_mechanic_build_ok "$canon" "$root" ;;
    repair) _team_mechanic_repair_ok "$canon" "$root" ;;
    *) _team_mechanic_fail "DNW_MECHANIC_MODE must be build or repair" ;;
  esac
}

team_mechanic_write_ok() {
  local path="${1:-}" root canon
  [ -n "$path" ] || _team_mechanic_fail "empty path" || return 1
  root="$(_team_mechanic_root)" || return 1
  canon="$(team_knowledge_canon "$path" 2>&1)" || {
    _team_mechanic_fail "${canon#team: knowledge: }"
    return 1
  }
  _team_mechanic_in_scope "$canon" "$root"
}

_team_mechanic_bash_openspec() {
  local i
  [ "${TB_WORDS[1]:-}" = validate ] && [ "${#TB_WORDS[@]}" -ge 3 ] && [ "${#TB_WORDS[@]}" -le 4 ] || return 1
  for ((i = 2; i < ${#TB_WORDS[@]}; i++)); do
    case "${TB_WORDS[$i]}" in
      --strict | --all) ;;
      -* | "" | *[!a-z0-9._-]*) return 1 ;;
    esac
  done
}

team_mechanic_bash_ok() {
  _team_bash_split "${1:-}" || return 1
  [ "${#TB_WORDS[@]}" -gt 0 ] || _team_mechanic_fail "empty command" || return 1
  case "${TB_WORDS[0]}" in
    openspec) _team_mechanic_bash_openspec ;;
    *) false ;;
  esac || _team_mechanic_fail "the mechanic may run only openspec validate <id|--all> [--strict], one plain command; the script runs tests in a sandbox"
}

team_mechanic_chief_ok() {
  local cmd="${1:-}" arg
  case "$cmd" in
    "team-mechanic build --detach '"*"'")
      arg="${cmd#team-mechanic build --detach \'}"
      arg="${arg%\'}"
      case "$arg" in
        *"'"* | *[[:cntrl:]]*) _team_mechanic_fail "the description may not hold a single quote or control character" ;;
        "") _team_mechanic_fail "the description is empty" ;;
      esac
      ;;
    "team-mechanic repair --detach") ;;
    "team-mechanic repair --detach "*)
      arg="${cmd#team-mechanic repair --detach }"
      case "$arg" in
        --recent) ;;
        -* | *[!A-Za-z0-9_.-]* | "") _team_mechanic_fail "team-mechanic repair takes --recent or a run key of letters, digits, dot, underscore and hyphen" ;;
      esac
      ;;
    *) _team_mechanic_fail "only team-mechanic build --detach '<description>' and team-mechanic repair --detach [--recent|<run key>] are allowed" ;;
  esac
}

_team_usage() {
  echo "team: $1" >&2
  return 2
}

_team_is_sha() {
  case "$1" in *[!0-9a-f]*) return 1 ;; esac
  [ "${#1}" -eq 40 ]
}

_team_repo_ok() {
  local owner="${1%%/*}" name="${1#*/}"
  case "$1" in */*) ;; *) return 1 ;; esac
  case "$owner$name" in '' | *[!A-Za-z0-9._-]*) return 1 ;; esac
  [ -n "$owner" ] && [ -n "$name" ] || return 1
  case "$owner/$name" in ./* | ../* | */. | */..) return 1 ;; esac
}

_team_trusted_path_ok() {
  case "$1" in '' | /* | */ | *[!A-Za-z0-9._/-]*) return 1 ;; esac
  case "/$1/" in */./* | */../* | *//*) return 1 ;; esac
}

_team_branch_ok() {
  case "$1" in
    "" | -* | */ | /* | *..* | *//* | *.lock) return 1 ;;
  esac
  case "$1" in
    *[!A-Za-z0-9._/-]*) return 1 ;;
  esac
}

_team_default_sha() {
  local branch out rc=0
  branch="$(gh api "repos/$1" --jq .default_branch 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "team: trusted read: cannot resolve the default branch of $1: $branch" >&2
    return 1
  fi
  if ! _team_branch_ok "$branch"; then
    echo "team: trusted read: the default branch of $1 is not a usable name" >&2
    return 1
  fi
  out="$(gh api "repos/$1/commits/$branch" --jq .sha 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "team: trusted read: cannot resolve $branch of $1: $out" >&2
    return 1
  fi
  if ! _team_is_sha "$out"; then
    echo "team: trusted read: the default branch of $1 did not resolve to a sha" >&2
    return 1
  fi
  printf '%s\n' "$out"
}

_team_sha_visible() {
  local out
  out="$(gh api "repos/$1/commits/$2" --jq .sha 2>&1)" || {
    echo "team: trusted read: cannot confirm $2 exists in $1: $out" >&2
    return 1
  }
  [ "$out" = "$2" ] || {
    echo "team: trusted read: $2 did not resolve in $1" >&2
    return 1
  }
}

_TEAM_READ_MAX=1048576

_team_read_print() {
  local size
  size="$(wc -c <"$1")" || return 1
  if [ "$size" -gt "$_TEAM_READ_MAX" ]; then
    echo "team: trusted read: $2 is larger than $_TEAM_READ_MAX bytes" >&2
    return 1
  fi
  cat "$1"
}

team_read_trusted() {
  local repo="${1:-}" path="${2:-}" sha="${3:-}" out outf errf rc=0
  _team_repo_ok "$repo" || { _team_usage "trusted read: bad repo '$repo'"; return; }
  _team_trusted_path_ok "$path" || { _team_usage "trusted read: bad path '$path'"; return; }
  if [ -z "$sha" ]; then
    sha="$(_team_default_sha "$repo")" || return 1
  elif ! _team_is_sha "$sha"; then
    _team_usage "trusted read: '$sha' is not a full sha"
    return
  fi
  outf="$(mktemp)" || {
    echo "team: trusted read: cannot create a scratch file" >&2
    return 1
  }
  errf="$(mktemp)" || {
    rm -f "$outf"
    echo "team: trusted read: cannot create a scratch file" >&2
    return 1
  }
  gh api -H 'Accept: application/vnd.github.raw+json' "repos/$repo/contents/$path?ref=$sha" >"$outf" 2>"$errf" || rc=$?
  out="$(cat "$errf")"
  if [ "$rc" -eq 0 ]; then
    _team_read_print "$outf" "$repo:$path at $sha" || rc=1
    rm -f "$outf" "$errf"
    return "$rc"
  fi
  rm -f "$outf" "$errf"
  case "$out" in
    *"Not Found (HTTP 404)"*)
      _team_sha_visible "$repo" "$sha" || return 1
      echo "team: trusted read: $repo:$path is missing at $sha" >&2
      return 3
      ;;
  esac
  echo "team: trusted read: $repo:$path at $sha: $out" >&2
  return 1
}

_TEAM_GIT_ENV_KEEP="LANG LC_ALL LC_CTYPE TERM TMPDIR GH_CONFIG_DIR GH_TOKEN GITHUB_TOKEN GH_HOST XDG_CONFIG_HOME"
_TEAM_GIT_NET_CMDS=" fetch clone push "
_TEAM_GIT_LOCAL_CMDS=" status log rev-parse diff show rev-list cat-file ls-files ls-tree merge-base symbolic-ref branch checkout add commit "
_TEAM_GIT_HELPER='credential.https://github.com.helper=!gh auth git-credential'

_team_canon() {
  (cd -P "$1" 2>/dev/null && pwd -P)
}

_team_in_run_root() {
  local state cstate cdir sub croot
  state="$(team_state_path)" || return 2
  if ! cstate="$(_team_canon "$state")"; then
    [ -e "$state" ] || [ -L "$state" ] || return 1
    return 2
  fi
  cdir="$(_team_canon "$1")" || return 2
  for sub in runs quarantine; do
    case "$cdir/" in "$cstate/$sub/"*) return 0 ;; esac
    if croot="$(_team_canon "$state/$sub")"; then
      case "$cdir/" in "$croot/"*) return 0 ;; esac
    fi
  done
  return 1
}

_team_git_run() {
  local proto="$1" v
  local -a e
  shift
  e=("PATH=$PATH" "HOME=${HOME:-/}")
  for v in $_TEAM_GIT_ENV_KEEP; do
    [ -z "${!v:-}" ] || e+=("$v=${!v}")
  done
  env -i "${e[@]}" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0 \
    git -c core.hooksPath=/dev/null -c core.fsmonitor=false -c "protocol.file.allow=$proto" -c protocol.ext.allow=never \
    -c credential.helper= -c core.askPass= -c safe.bareRepository=explicit -c core.commitGraph=false \
    -c diff.ignoreSubmodules=all -c submodule.recurse=false "$@"
}

_team_github_url_ok() {
  local rest="${1#https://github.com/}"
  [ "$rest" != "$1" ] || return 1
  case "$rest" in *.git) ;; *) return 1 ;; esac
  rest="${rest%.git}"
  _team_repo_ok "$rest"
}

_team_git_value_ok() {
  case "$1" in
    remote.origin.url) _team_github_url_ok "$2" ;;
    remote.origin.fetch) [ "$2" = '+refs/heads/*:refs/remotes/origin/*' ] ;;
    branch.*.remote) [ "$2" = origin ] || [ "$2" = . ] ;;
    user.name | user.email) case "$2" in *[[:cntrl:]]*) return 1 ;; esac ;;
  esac
}

_team_git_key_ok() {
  case "$1" in
    core.repositoryformatversion | core.filemode | core.bare | core.logallrefupdates | core.ignorecase | core.precomposeunicode | core.symlinks) return 0 ;;
    remote.origin.url | remote.origin.fetch | branch.*.remote | branch.*.merge | user.name | user.email) return 0 ;;
  esac
  return 1
}

_team_git_config_ok() {
  local dir="$1" list line key
  list="$(_team_git_run never config --file "$dir/.git/config" --no-includes --list)" || {
    echo "team: git: refusing git: cannot read the local config of $dir" >&2
    return 1
  }
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    key="${line%%=*}"
    if ! _team_git_key_ok "$key" || ! _team_git_value_ok "$key" "${line#*=}"; then
      echo "team: git: refusing git: unsafe local config $key" >&2
      return 1
    fi
  done <<EOF2
$list
EOF2
}

_team_git_dotgit_ok() {
  local dir="$1" extra
  if [ -L "$dir/.git" ] || [ -f "$dir/.git" ]; then
    echo "team: git: refusing a gitfile or symlinked .git in $dir" >&2
    return 1
  fi
  [ -d "$dir/.git" ] || {
    echo "team: git: refusing $dir: it is not the root of a work tree" >&2
    return 1
  }
  for extra in commondir gitdir worktrees objects/info/alternates info/grafts shallow; do
    if [ -e "$dir/.git/$extra" ] || [ -L "$dir/.git/$extra" ]; then
      echo "team: git: refusing git: .git holds $extra" >&2
      return 1
    fi
  done
  if [ -L "$dir/.git/config" ] || [ ! -f "$dir/.git/config" ] || [ -L "$dir/.git/HEAD" ] || [ ! -f "$dir/.git/HEAD" ]; then
    echo "team: git: refusing git: .git/config or .git/HEAD is not a regular file" >&2
    return 1
  fi
}

_team_git_nested_ok() {
  local found
  found="$(find "$1" -mindepth 2 -iname .git -print)" || {
    echo "team: git: refusing git: cannot scan $1 for nested repositories" >&2
    return 1
  }
  if [ -n "$found" ]; then
    echo "team: git: refusing git: nested repository under the work tree: $(printf '%s\n' "$found" | head -n 1)" >&2
    return 1
  fi
}

_team_git_gitlink_ok() {
  local dir="$1" index
  index="$(_team_git_run never --git-dir="$dir/.git" --work-tree="$dir" ls-files -s)" || {
    echo "team: git: refusing git: cannot read the index of $dir" >&2
    return 1
  }
  case "$index" in
    "160000 "* | *$'\n'"160000 "*)
      echo "team: git: refusing git: the index holds a gitlink" >&2
      return 1
      ;;
  esac
}

_team_git_inside_repo() {
  local p="$1"
  while [ "$p" != / ] && [ -n "$p" ]; do
    if [ -e "$p/.git" ] || [ -L "$p/.git" ]; then
      return 0
    fi
    p="$(dirname "$p")"
  done
  return 1
}

_team_git_push_ref_ok() {
  local src="${1%%:*}" dst="${1#*:}"
  case "$1" in *:*) [ "$src" = "$dst" ] || return 1 ;; esac
  case "$src" in
    refs/heads/team/* | refs/heads/team-proof/*) ;;
    *) return 1 ;;
  esac
  case "$src" in *[!A-Za-z0-9._/-]* | *..*) return 1 ;; esac
}

_team_git_word_ok() {
  case "$3:$1" in
    push:*) _team_git_push_ref_ok "$1"; return ;;
  esac
  case "$1" in
    -* | *[[:cntrl:]]*) return 1 ;;
    *://* | *::* | *@*) [ "$1" = "$2" ] ;;
    *:*) case "$1" in +refs/* | refs/*) return 0 ;; esac; return 1 ;;
  esac
}

_team_git_flag_ok() {
  case "$1:$2" in
    fetch:-q | fetch:--quiet | fetch:-p | fetch:--prune | fetch:--no-tags | fetch:--tags | fetch:--no-recurse-submodules) return 0 ;;
    push:-q | push:--quiet | push:--atomic | push:--no-recurse-submodules) return 0 ;;
    clone:-q | clone:--quiet | clone:--no-checkout | clone:-n | clone:--no-tags | clone:--no-recurse-submodules) return 0 ;;
  esac
  return 1
}

_team_git_net_ok() {
  local dir="$1" sub="$2" url="" word origin npos=0
  shift 2
  for word in "$@"; do
    case "$word" in
      -*) _team_git_flag_ok "$sub" "$word" || { echo "team: git: refusing git $sub: option $word is not allowed" >&2; return 1; } ;;
      *)
        if [ -z "$url" ]; then
          _team_github_url_ok "$word" || { echo "team: git: refusing git $sub: the first argument must be the GitHub URL" >&2; return 1; }
          url="$word"
        else
          npos=$((npos + 1))
          if [ "$sub" = clone ]; then
            case "$word" in /* | *..* | *[[:cntrl:]]*) echo "team: git: refusing git clone: the destination must be a relative path without .." >&2; return 1 ;; esac
          fi
          _team_git_word_ok "$word" "$url" "$sub" || { echo "team: git: refusing git $sub: argument $word is not allowed" >&2; return 1; }
        fi
        ;;
    esac
  done
  [ -n "$url" ] || { echo "team: git: refusing git $sub: no GitHub URL on the command line" >&2; return 1; }
  [ "$sub" != clone ] || return 0
  if [ "$sub" = push ] && [ "$npos" -lt 1 ]; then
    echo "team: git: refusing git push: name at least one refspec" >&2
    return 1
  fi
  origin="$(_team_git_run never config --file "$dir/.git/config" --no-includes --get remote.origin.url)" || [ "$?" -eq 1 ] || {
    echo "team: git: refusing git $sub: cannot read remote.origin.url" >&2
    return 1
  }
  [ -n "$origin" ] && [ "$origin" = "$url" ] || { echo "team: git: refusing git $sub: $url is not this repository's origin" >&2; return 1; }
}

_team_git_local_ok() {
  local word
  shift
  for word in "$@"; do
    case "$word" in
      --conflict | --conflict=* | --reflog) ;;
      -c | -x | --conf* | --upl* | --rec* | --exe* | --ext* | --tem* | --ref* | --out* | --tex* | --git-dir* | --work-tree* | --super* | --no-index) echo "team: git: refusing git: option $word is not allowed" >&2; return 1 ;;
    esac
  done
}

team_git_trusted() {
  local dir="." sub canon rc
  if [ "${1:-}" = "-C" ]; then
    [ "$#" -ge 3 ] || { _team_usage "git: usage: team_git_trusted [-C <dir>] <subcommand> <args>"; return; }
    dir="$2"
    shift 2
  fi
  [ "$#" -ge 1 ] || { _team_usage "git: usage: team_git_trusted [-C <dir>] <subcommand> <args>"; return; }
  sub="$1"
  case "$sub" in -*) echo "team: git: no global options before the subcommand: $sub" >&2; return 1 ;; esac
  canon="$(_team_canon "$dir")" || { echo "team: git: $dir is not a directory" >&2; return 1; }
  _team_in_run_root "$canon" && rc=0 || rc=$?
  if [ "$rc" -ne 1 ]; then
    echo "team: git: refusing git in a run directory: $dir" >&2
    return 1
  fi
  case "$sub" in *[[:space:]]*) echo "team: git: refusing git: bad subcommand" >&2; return 1 ;; esac
  case "$_TEAM_GIT_NET_CMDS$_TEAM_GIT_LOCAL_CMDS" in *" $sub "*) ;; *) echo "team: git: refusing git $sub: not an allowed subcommand" >&2; return 1 ;; esac
  if [ "$sub" = clone ]; then
    ! _team_git_inside_repo "$canon" || { echo "team: git: refusing git clone inside a repository" >&2; return 1; }
    _team_git_net_ok "$canon" clone "${@:2}" || return 1
    (cd "$canon" && _team_git_run never -c "$_TEAM_GIT_HELPER" "$@")
    return
  fi
  _team_git_dotgit_ok "$canon" && _team_git_config_ok "$canon" && _team_git_gitlink_ok "$canon" && _team_git_nested_ok "$canon" || return 1
  case "$_TEAM_GIT_NET_CMDS" in
    *" $sub "*)
      _team_git_net_ok "$canon" "$sub" "${@:2}" || return 1
      _team_git_run never --git-dir="$canon/.git" --work-tree="$canon" -c "$_TEAM_GIT_HELPER" "$@"
      return
      ;;
  esac
  _team_git_local_ok "$@" || return 1
  _team_git_run never --git-dir="$canon/.git" --work-tree="$canon" "$@"
}

_team_mounts() {
  mount
}

_team_identity_ok() {
  local v
  for v in "$1" "$2"; do
    case "$v" in '' | *[[:cntrl:]]* | *'<'* | *'>'* | [[:space:]]* | *[[:space:]]) return 1 ;; esac
  done
  case "$2" in ?*@?*) ;; *) return 1 ;; esac
  case "${2#*@}" in *@*) return 1 ;; esac
}

_team_seed_parents_ok() {
  local p="$1" state
  state="$(team_state_path)" || return 1
  while case "$p" in */) true ;; *) false ;; esac; do p="${p%/}"; done
  case "$p/" in
    "$state/"*) ;;
    *) echo "team: seed: $1 is outside the state dir ($state)" >&2; return 1 ;;
  esac
  case "$p/" in
    */./* | */../* | *//*) echo "team: seed: $1 is outside the state dir ($state)" >&2; return 1 ;;
  esac
  while [ "$p" != "$state" ]; do
    if [ -L "$p" ]; then
      echo "team: seed: $p is a symlink or has a symlinked parent" >&2
      return 1
    fi
    p="$(dirname "$p")"
  done
}

_team_seed_dest_ok() {
  local dest="$1" listing mounts canon
  _team_seed_parents_ok "$dest" || return 1
  if [ -e "$dest" ]; then
    [ -d "$dest" ] || { echo "team: seed: $dest is not a directory" >&2; return 1; }
    listing="$(ls -A "$dest")" || { echo "team: seed: cannot list $dest" >&2; return 1; }
    [ -z "$listing" ] || { echo "team: seed: $dest is not empty" >&2; return 1; }
  fi
  mkdir -p "$dest" || { echo "team: seed: cannot create $dest" >&2; return 1; }
  canon="$(_team_canon "$dest")" || return 1
  mounts="$(_team_mounts)" || { echo "team: seed: cannot list mounts" >&2; return 1; }
  case "$mounts" in
    *" on $canon "*)
      echo "team: seed: $dest is mounted" >&2
      return 1
      ;;
  esac
}

_team_seed_cache_ok() {
  local cache="$1" rc=0
  [ -d "$cache" ] || { echo "team: seed: no cache at $cache" >&2; return 1; }
  _team_in_run_root "$cache" && rc=0 || rc=$?
  [ "$rc" -eq 1 ] || { echo "team: seed: the cache is inside a run directory" >&2; return 1; }
  _team_git_dotgit_ok "$cache" && _team_git_config_ok "$cache"
}

_team_seed_clone() {
  local repo="$1" cache="$2" sha="$3" dest="$4" name="$5" email="$6" seen
  mkdir -p "$dest" && _team_git_run never init --quiet --template= -- "$dest" || {
    echo "team: seed: cannot create a repository in $dest" >&2
    return 1
  }
  _team_git_run never -C "$dest" config core.logAllRefUpdates false || return 1
  _team_git_run always -C "$dest" fetch --quiet --no-tags --no-write-fetch-head -- "$cache" '+refs/remotes/origin/*:refs/remotes/cache/*' || {
    echo "team: seed: fetch from $cache failed" >&2
    return 1
  }
  seen="$(_team_git_run never -C "$dest" for-each-ref --contains "$sha" --format='%(refname)' refs/remotes/cache)" && [ -n "$seen" ] || {
    echo "team: seed: $sha is not reachable from the cache's remote refs" >&2
    return 1
  }
  _team_git_run never -C "$dest" checkout --quiet --detach "$sha" -- || return 1
  _team_git_run never -C "$dest" config user.name "$name" || return 1
  _team_git_run never -C "$dest" config user.email "$email" || return 1
  _team_git_run never -C "$dest" remote add origin "https://github.com/$repo.git" || return 1
  _team_git_dotgit_ok "$dest" && _team_git_config_ok "$dest"
}

team_git_seed() {
  local repo="${1:-}" sha="${2:-}" dest="${3:-}" name="${4:-}" email="${5:-}" cache
  _team_repo_ok "$repo" && [ -n "$dest" ] || { _team_usage "seed: usage: team_git_seed <owner/repo> <sha> <dest> <name> <email>"; return; }
  _team_is_sha "$sha" || { _team_usage "seed: '$sha' is not a full sha"; return; }
  _team_identity_ok "$name" "$email" || { _team_usage "seed: bad identity"; return; }
  cache="$(team_state_path)/repos/$repo"
  _team_seed_cache_ok "$cache" || return 1
  _team_seed_dest_ok "$dest" || return 1
  _team_seed_clone "$repo" "$cache" "$sha" "$dest" "$name" "$email"
}

_team_out_walk() {
  local rel="$2" cur="$1" part
  while [ "$rel" != "${rel#*/}" ]; do
    part="${rel%%/*}"
    rel="${rel#*/}"
    cur="$cur/$part"
    if [ -L "$cur" ]; then
      echo "team: out: $cur is a symlink" >&2
      return 1
    fi
    [ -d "$cur" ] || return 3
  done
  [ -e "$cur/$rel" ] || [ -L "$cur/$rel" ] || return 3
}

_team_out_regular() {
  local f="$1" cap="$2"
  if [ -L "$f" ]; then
    echo "team: out: $f is a symlink" >&2
    return 1
  fi
  if [ -z "$(find "$f" -maxdepth 0 -type f 2>/dev/null)" ]; then
    echo "team: out: $f is not a regular file" >&2
    return 1
  fi
  if [ -z "$(find "$f" -maxdepth 0 -type f -links 1 2>/dev/null)" ]; then
    echo "team: out: $f has a link count above 1" >&2
    return 1
  fi
  if [ -z "$(find "$f" -maxdepth 0 -type f -size "-$((cap + 1))c" 2>/dev/null)" ]; then
    echo "team: out: $f is larger than $cap bytes" >&2
    return 1
  fi
}

_team_out_args_ok() {
  local dir="$1" name="$2" cap="$3" dest="$4"
  case "$dir" in /*) ;; *) _team_usage "out: '$dir' is not an absolute directory"; return 2 ;; esac
  _team_trusted_path_ok "$name" || { _team_usage "out: bad name '$name'"; return 2; }
  case "$cap" in '' | 0* | *[!0-9]*) _team_usage "out: '$cap' is not a positive byte count"; return 2 ;; esac
  [ -n "$dest" ] || { _team_usage "out: usage: team_out_copy <dir> <name> <cap> <dest>"; return 2; }
}

_team_out_bounded_copy() {
  local src="$1" cap="$2" dest="$3" part="$3.part" size
  if ! head -c "$((cap + 1))" <"$src" >"$part"; then
    rm -f "$part"
    echo "team: out: cannot read $src" >&2
    return 1
  fi
  size="$(wc -c <"$part")" || return 1
  if [ "$size" -gt "$cap" ]; then
    rm -f "$part"
    echo "team: out: $src grew past $cap bytes while it was copied" >&2
    return 1
  fi
  mv "$part" "$dest" || {
    rm -f "$part"
    echo "team: out: cannot place $dest" >&2
    return 1
  }
}

team_out_copy() {
  local dir="${1:-}" name="${2:-}" cap="${3:-}" dest="${4:-}" rc=0
  _team_out_args_ok "$dir" "$name" "$cap" "$dest" || return 2
  if [ -L "${dir%/}" ] || [ ! -d "$dir" ]; then
    echo "team: out: $dir is not a plain directory" >&2
    return 1
  fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "team: out: $dest already exists" >&2
    return 1
  fi
  _team_out_walk "${dir%/}" "$name" || { rc=$?; return "$rc"; }
  _team_out_regular "${dir%/}/$name" "$cap" || return 1
  _team_out_bounded_copy "${dir%/}/$name" "$cap" "$dest"
}
