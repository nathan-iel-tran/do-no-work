#!/bin/bash
# permissionDecision deny blocks the tool call: https://code.claude.com/docs/en/hooks

LIB="$HOME/.local/bin/team-lib.sh"
FILE_TOOLS="Edit Write MultiEdit NotebookEdit"
GUARDED_TOOLS="$FILE_TOOLS Bash"
finished=0
input=""

guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }

deny() {
  finished=1
  guard_log team-chief-write-guard "$2" deny "$input" "$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
  jq -nc --arg r "team-chief-write-guard: $1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}' ||
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"team-chief-write-guard failed"}}\n'
  exit 0
}

trap '[ "$finished" = 1 ] || deny "the guard failed unexpectedly, so the edit is blocked" hook-failed' EXIT

is_chief() {
  local agent
  [ "${DNW_TEAM_ROLE:-}" != chief ] || return 0
  agent="$(printf '%s' "$input" | jq -r 'if type == "object" then (.agent_type // "") else "" end' 2>/dev/null)" || {
    echo "team-chief-write-guard: hook input is not JSON" >&2
    return 1
  }
  [ "$agent" = chief ]
}

target_path() {
  printf '%s' "$input" | jq -er 'if (.tool_input | type) == "object" then (.tool_input.file_path // .tool_input.notebook_path // "") else error("no tool_input") end'
}

check_file() {
  local path reason
  path="$(target_path 2>/dev/null)" || deny "the tool call has no readable path" path-missing
  reason="$(team_knowledge_write_ok "$path" 2>&1)" || deny "${reason:-$path is not an allowed write target}" outside-scope
}

CG_MAX_INPUT=1048576
CG_MAX_BYTES=2048
CG_MAX_WORDS=64
CG_LABELS_ADD="ready needs-human role:design epic"
CG_LABELS_REMOVE="question needs-human"
CG_OUTPUT="json::v jq:q:jq"
CG_LIST="label:l:filter state:s:v limit:L:v assignee:a:v author:A:v"
CG_GIT_LONG="oneline stat: name-only name-status numstat shortstat patch follow check cached staged all graph decorate reverse merges no-merges first-parent no-ext-diff no-textconv abbrev-commit pretty: format= grep= since= until= author= date= max-count= output-indicator-new= output-indicator-old= porcelain: branch short: others modified exclude-standard show-toplevel abbrev-ref is-inside-work-tree verify tags always"
CG_GIT_SHORT="-p -r -o -s -n -sn -ns"

cg_table() {
  CG_ARGS=number
  CG_QUERY="$CG_VERB"
  case "$CG_VERB" in
    "issue create")
      CG_SPEC="title:t:v body:b:v body-file:F:file label:l:add"
      CG_ARGS=none
      ;;
    "issue comment") CG_SPEC="body:b:v body-file:F:file" ;;
    "issue edit") CG_SPEC="title:t:v body:b:v body-file:F:file add-label::add remove-label::remove" ;;
    "issue view" | "pr view") CG_SPEC="comments:c:b $CG_OUTPUT" ;;
    "issue list")
      CG_SPEC="$CG_LIST milestone:m:v $CG_OUTPUT"
      CG_ARGS=none
      CG_QUERY="search issues"
      ;;
    "pr list")
      CG_SPEC="$CG_LIST base:B:v head:H:v draft:d:b $CG_OUTPUT"
      CG_ARGS=none
      CG_QUERY="search issues"
      ;;
    "search issues")
      CG_SPEC="label::filter state::v limit:L:v sort::v order::v assignee::v author::v created::v updated::v closed::v match::v language::v milestone::v include-prs::b $CG_OUTPUT"
      CG_ARGS=any
      ;;
    "search code")
      CG_SPEC="language::v filename::v extension::v match::v limit:L:v $CG_OUTPUT"
      CG_ARGS=any
      ;;
    *)
      _team_bash_fail "gh $CG_VERB is not allowed: the chief may run gh issue create|view|comment|edit|list, gh search issues|code, gh pr view|list and gh api GET reads of repos/<owner>/<repo>/..."
      return
      ;;
  esac
  CG_SPEC="repo:R:repo $CG_SPEC"
}

cg_lookup() {
  local by="$1" want="$2" entry long short
  for entry in $CG_SPEC; do
    long="${entry%%:*}"
    short="${entry#*:}"
    short="${short%%:*}"
    if [ "$by" = long ]; then
      [ "$long" = "$want" ] || continue
    else
      [ "$short" = "$want" ] || continue
    fi
    CG_FLAG="--$long"
    CG_KIND="${entry##*:}"
    return 0
  done
  _team_bash_fail "gh $CG_VERB $3 is not allowed: it is not one of the flags the chief may use with gh $CG_VERB"
}

cg_repo() {
  local err=""
  case "$2" in
    *[!A-Za-z0-9_./-]* | *.[Gg][Ii][Tt] | */. | */..) ;;
    *) err="$(team_repo_allowed_local "$2" 2>&1)" && return 0 ;;
  esac
  _team_bash_fail "$1 $2 is not a repo the chief may read, search or write to: it must be one plain owner/repo matching allow_repos and not in deny_repos, the engine repo or the private config repo${err:+ ($err)}"
}

cg_label() {
  local rest="$1," name entry allowed="$CG_LABELS_ADD" found
  [ "$CG_KIND" != remove ] || allowed="$CG_LABELS_REMOVE"
  case "$1" in
    *'"'*)
      _team_bash_fail "a label value with a double quote is not allowed: gh reads it as CSV, so a quote can hide a label name"
      return
      ;;
  esac
  while [ -n "$rest" ]; do
    name="${rest%%,*}"
    rest="${rest#*,}"
    if [ "$CG_KIND" = filter ]; then
      case "$name" in
        [Rr][Ee][Vv][Ii][Ee][Ww][Ee][Dd])
          _team_bash_fail "the REVIEWED label is applied by the review check or the owner, never by the chief"
          return
          ;;
      esac
      continue
    fi
    found=0
    for entry in $allowed; do
      [ "$name" != "$entry" ] || found=1
    done
    [ "$found" = 1 ] || _team_bash_fail "the chief may add only the labels '$CG_LABELS_ADD' and remove only '$CG_LABELS_REMOVE', not '$name'" || return 1
  done
}

cg_value() {
  case "$CG_KIND" in
    repo | file)
      case " $CG_SEEN " in
        *" $CG_KIND "*)
          _team_bash_fail "gh $CG_VERB takes $CG_FLAG once: gh would use the last one"
          return
          ;;
      esac
      CG_SEEN="$CG_SEEN $CG_KIND"
      if [ "$CG_KIND" = repo ]; then cg_repo "gh -R" "$1"; else _team_bash_scope_path "$1"; fi
      ;;
    add | remove | filter) cg_label "$1" ;;
    jq)
      case "$1" in *[Ee][Nn][Vv]*) _team_bash_fail "a --jq program may not read the environment (env, \$ENV), got '$1'" ;; esac
      ;;
    header)
      case "$1" in [Aa]ccept:*) return 0 ;; esac
      _team_bash_fail "gh api allows only an Accept header, not '$1'"
      ;;
    method)
      case "$1" in GET | get) return 0 ;; esac
      _team_bash_fail "gh api is read-only for the chief: -X/--method must be GET, not '$1'"
      ;;
  esac
}

cg_flags() {
  local i="$1" n="${#TB_WORDS[@]}" word name rest
  CG_ARGV=()
  CG_SEEN=""
  while [ "$i" -lt "$n" ]; do
    word="${TB_WORDS[$i]}"
    i=$((i + 1))
    rest=""
    case "$word" in
      --)
        _team_bash_fail "gh $CG_VERB takes no '--': the words after it are read as arguments, not flags"
        return
        ;;
      --*)
        name="${word#--}"
        cg_lookup long "${name%%=*}" "${word%%=*}" || return 1
        case "$name" in
          *=*)
            [ "$CG_KIND" != b ] || _team_bash_fail "$CG_FLAG is a switch and takes no value" || return 1
            cg_value "${name#*=}" || return 1
            continue
            ;;
        esac
        [ "$CG_KIND" != b ] || continue
        ;;
      -?*)
        rest="${word#-}"
        while [ -n "$rest" ]; do
          cg_lookup short "${rest:0:1}" "-${rest:0:1}" || return 1
          rest="${rest:1}"
          [ "$CG_KIND" = b ] || break
          case "$rest" in =*) _team_bash_fail "$CG_FLAG is a switch and takes no value" || return 1 ;; esac
        done
        [ "$CG_KIND" != b ] || continue
        case "$rest" in =?*) rest="${rest#=}" ;; esac
        ;;
      *)
        CG_ARGV[${#CG_ARGV[@]}]="$word"
        continue
        ;;
    esac
    if [ -z "$rest" ]; then
      [ "$i" -lt "$n" ] || _team_bash_fail "$CG_FLAG needs a value" || return 1
      rest="${TB_WORDS[$i]}"
      i=$((i + 1))
    fi
    cg_value "$rest" || return 1
  done
}

cg_endpoint() {
  local path="${1%%\?*}" query="" repo
  case "$1" in *\?*) query="${1#*\?}" ;; esac
  case "/$path/" in
    */./* | *//* | *[%{}:#\ ]*) ;;
    /repos/?*/?*/*)
      case "$1" in
        *..*) ;;
        *)
          case "$query" in
            *[%{}#?\ ]*) ;;
            *)
              repo="${path#repos/}"
              path="${repo#*/}"
              cg_repo "gh api repo" "${repo%%/*}/${path%%/*}"
              return
              ;;
          esac
          ;;
      esac
      ;;
  esac
  _team_bash_fail "gh api takes one repos/<owner>/<repo>/... endpoint (no '%', '..', '.' or empty segment, no placeholder, space or '#'), got '$1'"
}

cg_args() {
  local arg
  case "$CG_ARGS" in
    any) return 0 ;;
    endpoint)
      [ "${#CG_ARGV[@]}" -eq 1 ] || _team_bash_fail "gh api takes one repos/<owner>/<repo>/... endpoint, got ${#CG_ARGV[@]}" || return 1
      cg_endpoint "${CG_ARGV[0]}"
      return
      ;;
  esac
  for arg in "${CG_ARGV[@]}"; do
    [ "$CG_ARGS" != none ] || _team_bash_fail "gh $CG_VERB takes no argument, got '$arg'" || return 1
    case "$arg" in
      "" | *[!0-9]*) _team_bash_fail "gh $CG_VERB takes issue or PR numbers only, not '$arg'" || return 1 ;;
    esac
  done
}

cg_gh() {
  local start=3
  CG_VERB="${TB_WORDS[1]:-} ${TB_WORDS[2]:-}"
  case "$CG_VERB" in
    "api "*)
      CG_VERB=api
      CG_SPEC="jq:q:jq paginate::b slurp::b header:H:header method:X:method"
      CG_ARGS=endpoint
      start=2
      ;;
    *) cg_table || return 1 ;;
  esac
  cg_flags "$start" || return 1
  cg_args || return 1
  [ "$CG_VERB" != api ] || return 0
  [ "${CG_SEEN#* repo}" != "$CG_SEEN" ] || _team_bash_fail "gh $CG_VERB needs -R <owner/repo> so the target repo can be checked" || return 1
  _team_bash_gh_words "$CG_QUERY"
}

cg_git_flag() {
  local name="${1#--}" entry digits
  case "$1" in
    --*)
      for entry in $CG_GIT_LONG; do
        case "$entry" in
          *=) case "$name" in "$entry"?*) return 0 ;; esac ;;
          *:) case "$name" in "${entry%:}" | "${entry%:}"=*) return 0 ;; esac ;;
          *) [ "$name" != "$entry" ] || return 0 ;;
        esac
      done
      ;;
    *)
      digits="${1#-}"
      digits="${digits#n}"
      case "$digits" in "" | *[!0-9]*) ;; *) return 0 ;; esac
      for entry in $CG_GIT_SHORT; do
        [ "$1" != "$entry" ] || return 0
      done
      ;;
  esac
  _team_bash_fail "git $1 is not allowed: it is not one of the read flags the chief may use, spelled in full"
}

cg_git() {
  local i=2 sub="${TB_WORDS[1]:-}" word paths=0
  case "$sub" in
    status | log | show | diff | rev-parse | ls-files | ls-tree | describe | shortlog) ;;
    *)
      _team_bash_fail "git ${sub:-} is not allowed: the chief may run git status, log, show, diff, rev-parse, ls-files, ls-tree, describe and shortlog"
      return
      ;;
  esac
  while [ "$i" -lt "${#TB_WORDS[@]}" ]; do
    word="${TB_WORDS[$i]}"
    i=$((i + 1))
    if [ "$paths" = 0 ]; then
      case "$word" in
        --)
          paths=1
          continue
          ;;
        -*)
          cg_git_flag "$word" || return 1
          continue
          ;;
      esac
    fi
    case "$word" in
      -* | /* | .. | ../* | */.. | */../*)
        _team_bash_fail "git argument '$word' is not allowed: no absolute path, '..' segment or dash-led path"
        return
        ;;
    esac
  done
}

chief_bash_ok() {
  local command="${1:-}"
  (LC_ALL=C && [ "${#command}" -le "$CG_MAX_BYTES" ]) || _team_bash_fail "the command is longer than $CG_MAX_BYTES bytes; put long text in a file and pass it with --body-file" || return 1
  case "$command" in
    *[[:cntrl:]]*)
      _team_bash_fail "newlines and control characters are not allowed"
      return
      ;;
  esac
  LC_ALL=C
  _team_bash_split "$command" || return 1
  [ "${#TB_WORDS[@]}" -le "$CG_MAX_WORDS" ] || _team_bash_fail "the command has more than $CG_MAX_WORDS words" || return 1
  case "${TB_WORDS[0]:-}" in
    gh) cg_gh ;;
    git) cg_git ;;
    *) team_knowledge_bash_ok "$command" ;;
  esac
}

check_bash() {
  local command reason
  command="$(printf '%s' "$input" | jq -er '.tool_input.command' 2>/dev/null)" || deny "the Bash call has no command" command-missing
  reason="$(chief_bash_ok "$command" 2>&1)" || deny "${reason:-the command is not allowed}" bash-denied
}

main() {
  local tool
  input="$(cat)" || deny "cannot read the hook input" stdin-failed
  is_chief || {
    finished=1
    exit 0
  }
  (LC_ALL=C && [ "${#input}" -le "$CG_MAX_INPUT" ]) || {
    input="{}"
    deny "the tool call is larger than $CG_MAX_INPUT bytes, so the guard does not read it" input-too-large
  }
  tool="$(printf '%s' "$input" | jq -er '.tool_name' 2>/dev/null)" || deny "the hook input has no tool_name" parse-failed
  case " $GUARDED_TOOLS " in *" $tool "*) ;; *)
    finished=1
    exit 0
    ;;
  esac
  [ -r "$LIB" ] || deny "team-lib.sh not found at $LIB, so the write scope cannot be read" lib-missing
  # shellcheck source=bin/team-lib.sh
  . "$LIB"
  team_config_load 2>/dev/null || deny "the team config does not load: $(team_config_load 2>&1 >/dev/null | head -n 1)" config-failed
  if [ "$tool" = Bash ]; then check_bash; else check_file; fi
  finished=1
  exit 0
}

main
