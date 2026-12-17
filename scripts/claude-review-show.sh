#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: claude-review-show.sh <diff|stat|log> [path ...]
       claude-review-show.sh chunk <id>
The only command the reviewer's Bash tool may run. Prints the pull request's diff (or its diffstat, or its
log with patches) for the pinned range REVIEW_BASE_REV...REVIEW_HEAD_SHA, optionally limited to changed files.
It takes no options and no revisions, so no argument can redirect the output to a file, diff an arbitrary
path or choose another range: every path must be a file the pull request changes.
chunk prints one chunk of a second-check plan: the file header and the changed lines of the chunk's slices,
read from the pinned diff and never from the plan's text. The id is c<number>; the plan is the JSON file named
by REVIEW_CHUNK_PLAN, and its head_sha must equal REVIEW_HEAD_SHA.
Env: REVIEW_BASE_REV (a branch or ref name), REVIEW_HEAD_SHA (a full commit id), REVIEW_CHUNK_PLAN (chunk only).
USAGE
}

die() {
  echo "claude-review-show: $1" >&2
  exit 2
}

CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/git.sh"

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  diff | stat | log | chunk) ;;
  *)
    usage >&2
    exit 2
    ;;
esac
mode="$1"
shift

base="${REVIEW_BASE_REV:-}"
head="${REVIEW_HEAD_SHA:-}"
[[ "$base" =~ ^[A-Za-z0-9._/-]+$ ]] && [ "${base#-}" = "$base" ] || die "REVIEW_BASE_REV is not a plain ref name"
[[ "$head" =~ ^[0-9a-f]{40}$ ]] || die "REVIEW_HEAD_SHA is not a full commit id"

changed=$(cr_git_isolated diff --name-only --no-renames "$base...$head") || die "cannot list the changed files"

require_changed_path() {
  [ "${1#-}" = "$1" ] || die "options are not accepted: $1"
  case "$1" in *$'\n'*) die "not a file this pull request changes: a path with a newline" ;; esac
  printf '%s\n' "$changed" | grep -Fxq -- "$1" || die "not a file this pull request changes: $1"
}

CHUNK_JQ=$(
  cat <<'JQ'
def num: type == "number" and . >= 0 and . == floor;
def side: type == "array" and length == 2 and all(.[]; num);
def parse_real:
  rtrimstr("\n") | split("\n")
  | [foreach .[] as $l ({h: -1, o: 0, n: 0, oc: 0, nc: 0, r: null};
      if .oc == 0 and .nc == 0 and ($l | test("^@@ -[0-9]+(,[0-9]+)? \\+[0-9]+(,[0-9]+)? @@")) then
        ($l | capture("^@@ -(?<os>[0-9]+)(,(?<oc>[0-9]+))? \\+(?<ns>[0-9]+)(,(?<nc>[0-9]+))? @@")) as $m
        | .h += 1 | .r = null
        | .o = ($m.os | tonumber) | .n = ($m.ns | tonumber)
        | .oc = ($m.oc // "1" | tonumber) | .nc = ($m.nc // "1" | tonumber)
      elif .h < 0 then .r = {k: "head", t: $l}
      elif .oc > 0 and $l[0:1] == "-" then .r = {k: "-", h: .h, n: .o, t: $l[1:]} | .o += 1 | .oc -= 1
      elif .nc > 0 and $l[0:1] == "+" then .r = {k: "+", h: .h, n: .n, t: $l[1:]} | .n += 1 | .nc -= 1
      elif $l[0:1] == "\\" then .r = null
      else .oc = 0 | .nc = 0 | .r = null end;
      .r)]
  | map(select(. != null));
def pick($recs; $k; $range):
  [$recs[] | select(.k == $k and .n >= $range[0] and .n < $range[0] + $range[1])];
def render($recs):
  . as $sl
  | pick($recs; "-"; $sl.old) as $del
  | pick($recs; "+"; $sl.new) as $add
  | if ($sl.old[1] + $sl.new[1]) == 0 or ($del | length) != $sl.old[1] or ($add | length) != $sl.new[1]
    then error("slice outside the pull request diff")
    elif ($del + $add | map(.h) | unique | length) != 1 then error("slice spans hunks")
    else ["@@ -\($sl.old[0]),\($sl.old[1]) +\($sl.new[0]),\($sl.new[1]) @@"]
      + [$del[] | "-" + .t] + [$add[] | "+" + .t]
    end;
parse_real as $recs
| [$recs[] | select(.k == "head") | .t] as $head
| if (($head[0] // "") | startswith("diff --git ")) | not then error("no diff for the chunk path") else . end
| if ($chunk.slices | type) != "array" then error("slices is not an array") else . end
| if any($chunk.slices[]; ((.old | side) and (.new | side)) | not) then error("malformed slice") else . end
| ($head + ([$chunk.slices[] | render($recs)[]])) | join("\n")
JQ
)

show_chunk() {
  [ $# -eq 1 ] || die "chunk takes one chunk id"
  local id="$1" plan="${REVIEW_CHUNK_PLAN:-}" plan_head chunk cpath real
  [[ "$id" =~ ^c[0-9]+$ ]] || die "not a chunk id: $id"
  [ -n "$plan" ] || die "REVIEW_CHUNK_PLAN is not set"
  [ -f "$plan" ] && [ -r "$plan" ] || die "cannot read the chunk plan"
  jq -e 'type == "object"' "$plan" > /dev/null 2>&1 || die "the chunk plan is not a JSON object"
  plan_head=$(jq -r 'if (.head_sha | type) == "string" then .head_sha else "" end' "$plan") || die "cannot read the chunk plan"
  [ "$plan_head" = "$head" ] || die "the chunk plan is for another head commit"
  chunk=$(jq -c --arg id "$id" '[.chunks | arrays | .[] | objects | select(.id == $id)] | if length == 1 then .[0] else empty end' "$plan") ||
    die "cannot read the chunk plan"
  [ -n "$chunk" ] || die "no chunk $id in the plan"
  cpath=$(jq -r 'if (.path | type) == "string" then .path else "" end' <<< "$chunk")
  [ -n "$cpath" ] || die "chunk $id has no path"
  require_changed_path "$cpath"
  real=$(cr_git_isolated diff --unified=0 --text --no-renames --no-textconv --no-ext-diff --no-color \
    --src-prefix=a/ --dst-prefix=b/ "$base...$head" -- "$cpath") || die "cannot read the diff of $cpath"
  printf '%s\n' "$real" | jq -R -s -r --argjson chunk "$chunk" "$CHUNK_JQ" || die "chunk $id does not match the pull request's diff"
}

if [ "$mode" = chunk ]; then
  show_chunk "$@"
  exit 0
fi

for path in "$@"; do
  require_changed_path "$path"
done

case "$mode" in
  diff) cr_git_isolated diff --text --no-renames --no-textconv --no-ext-diff --no-color "$base...$head" -- "$@" ;;
  stat) cr_git_isolated diff --stat --no-renames --no-ext-diff --no-color "$base...$head" -- "$@" ;;
  log) cr_git_isolated log -p --text --no-renames --no-textconv --no-ext-diff --no-color "$base..$head" -- "$@" ;;
esac
