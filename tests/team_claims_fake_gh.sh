#!/bin/bash
set -uo pipefail
G="$FAKE/gh"
[ "${1:-}" = api ] || exec "$FAKE_BASE_GH" "$@"
shift
args=("$@")
method=GET path="" body="" fields=0
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -f) fields=1; case "$2" in body=*) body="${2#body=}" ;; esac; shift 2 ;;
    -F) fields=1; shift 2 ;;
    -*) shift ;;
    *) [ -n "$path" ] || path="$1"; shift ;;
  esac
done
path="${path%%\?*}"
case "$method $path" in
  "POST repos/"*"/issues/"*"/comments" | "PATCH repos/"*"/issues/comments/"* | "DELETE repos/"*"/issues/comments/"* | "GET repos/"*"/issues/"*"/comments") ;;
  *) exec "$FAKE_BASE_GH" api "${args[@]}" ;;
esac
{ printf 'gh api'; for a in "${args[@]}"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"
die() { echo "$1" >&2; exit 1; }
[ "$method" != GET ] || [ "$fields" -eq 0 ] || die "gh: HTTP 422 (a field without -X GET makes gh send a POST)"
[ "$method" = GET ] || [ ! -f "$G/fail_$method" ] || die "gh: HTTP 500"
iso() { jq -rn --argjson t "$(cat "$G/clock" 2>/dev/null || echo 1767225600)" '$t | todate'; }
append() {
  local f="$1" login="$2" text="$3" id
  mkdir -p "$G/comments"
  [ -f "$f" ] || echo '[]' >"$f"
  id=$(($(cat "$G/comment_seq" 2>/dev/null || echo 1000) + 1))
  echo "$id" >"$G/comment_seq"
  jq -c --argjson id "$id" --arg l "$login" --arg b "$text" --arg t "$(iso)" '. + [{id: $id, user: {login: $l}, body: $b, created_at: $t, updated_at: $t}]' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
  LAST_ID="$id"
}
store_of() {
  local f
  for f in "$G"/comments/*.json; do
    [ -f "$f" ] || continue
    if jq -e --argjson id "${path##*/}" 'any(.[]; .id == $id)' "$f" >/dev/null; then printf '%s\n' "$f"; return 0; fi
  done
  return 1
}
rival() {
  local r="$G/$1"
  [ -f "$r" ] || return 0
  append "$G/comments/$k.json" "$(jq -r .login "$r")" "$(jq -r .body "$r")"
  rm -f "$r"
}
login="$(cat "$G/login" 2>/dev/null || echo alice)"
case "$method" in
  POST)
    k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
    rival rival_before
    [ ! -f "$G/post_bad" ] || { echo '{}'; exit 0; }
    append "$G/comments/$k.json" "$login" "$body"
    jq -c --argjson id "$LAST_ID" 'map(select(.id == $id)) | .[0]' "$G/comments/$k.json"
    rival rival_after
    ;;
  PATCH)
    f="$(store_of)" || die "gh: Not Found (HTTP 404)"
    jq -c --argjson id "${path##*/}" --arg b "$body" --arg t "$(iso)" 'map(if .id == $id then .body = $b | .updated_at = $t else . end)' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    echo '{}'
    ;;
  DELETE)
    f="$(store_of)" || die "gh: Not Found (HTTP 404)"
    jq -c --argjson id "${path##*/}" 'map(select(.id != $id))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    ;;
  GET)
    k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
    [ ! -f "$G/comments_fail_$k" ] || die "gh: HTTP 502"
    f="$G/comments/$k.json"
    [ ! -f "$G/page_object" ] || { echo '{"message":"x"}'; exit 0; }
    [ -f "$f" ] || { echo '[]'; exit 0; }
    size="$(cat "$G/page_size" 2>/dev/null || echo 100)"
    pages=$((($(jq length "$f") + size - 1) / size))
    [ "$pages" -gt 0 ] || pages=1
    for ((p = 0; p < pages; p++)); do
      [ "$(cat "$G/read_fail_page" 2>/dev/null || echo 0)" != "$((p + 1))" ] || die "gh: HTTP 502"
      jq -c --argjson s "$size" --argjson p "$p" '.[$p * $s:($p + 1) * $s]' "$f"
    done
    ;;
esac
