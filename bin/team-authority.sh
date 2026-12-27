#!/bin/bash
# shellcheck disable=SC2016 # jq programs: the dollar variables belong to jq
# shellcheck disable=SC2034 # the TEAM_APP_* variables are read by team-dispatch, which sources team-lib.sh

DENY_RULES='["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)","Bash(git push -f:*)","Bash(git push --no-verify:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git commit --no-verify:*)","Bash(git commit -n:*)","Bash(git config:*)","Bash(git -c:*)","Bash(git -*)","Bash(git --work-tree:*)","Bash(git --git-dir:*)","Bash(git replace:*)","Bash(git * --no-v*)","Bash(git commit -n*)","Bash(git commit * -n*)","Bash(git push *refs/heads/*)","Bash(git push *:heads/*)","Bash(git push * main)","Bash(git push * master)","Bash(git push * main *)","Bash(git push * master *)","Bash(git push *:main)","Bash(git push *:master)","Bash(git push *+main)","Bash(git push *+master)","Bash(git push *:main *)","Bash(git push *:master *)","Bash(git push *+main *)","Bash(git push *+master *)","Bash(git push * --force)","Bash(git push * --force *)","Bash(git push * -f)","Bash(git push * -f *)","Bash(git push *--m*)","Bash(git push *--b*)","Bash(git push *--al*)"]'

_TEAM_HARD_DENY='["Bash(rm:*)","Bash(sudo:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git push --force:*)","Bash(gh pr merge --admin:*)"]'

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
