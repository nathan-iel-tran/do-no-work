#!/bin/bash
set -euo pipefail
export LC_ALL=C

SMOKE=portability_test.sh
WORKFLOW_SUITE=ci_workflow_test.sh
SAFE_PATH='^[A-Za-z0-9_./@+-]+$'
GLOB_TAIL='["'"'"']?[*]'
REVIEW_EVAL_TREE=scripts/review-eval/
NOT_CODE=(':(exclude)tests' ':(exclude)docs' ':(exclude)changelog.d' ':(exclude)openspec' ':(exclude).github' ':(exclude)*.md' ':(exclude)package-lock.json')
SOURCE_LINE='(^|[^[:alnum:]_.-])(\.|source)[[:space:]]+["$]'
WORK=""

usage() {
  cat <<'USAGE'
Usage: scripts/ci-touched-suites.sh < changed-paths
Reads the changed file paths of a pull request or merge group, one per line, on stdin, from inside a git checkout of the
change, and prints one line for tests/run-all.sh --only: the comma-separated suites the change touches, or
"full" when it touches shared code, the test runner or a file no suite is known to exercise. The reason goes to stderr.
USAGE
}

cleanup() {
  if [ -n "$WORK" ]; then rm -rf "$WORK"; fi
}

note() { printf 'scope: %s\n' "$*" >&2; }

check_grep() {
  if [ -e "$WORK/grep-failed" ]; then
    echo "ci-touched-suites: git grep failed" >&2
    exit 3
  fi
}

full() {
  check_grep
  note "full ($1)"
  echo full
  exit 0
}

escape_re() { printf '%s' "$1" | sed 's/[.+]/\\&/g'; }

word_re() { printf '(^|[^[:alnum:]_-])%s([^[:alnum:]_-]|$)' "$(escape_re "$1")"; }

tracked_grep() {
  local rc=0
  git grep "$@" || rc=$?
  if [ "$rc" -gt 1 ]; then : >"$WORK/grep-failed"; fi
  return 0
}

suites_naming() {
  tracked_grep -lIE -e "$1" -- 'tests/*_test.sh' | sed -n 's#^tests/\([^/]*_test\.sh\)$#\1#p'
}

helpers_naming() {
  tracked_grep -lIE -e "$1" -- tests ':(exclude)tests/*_test.sh' ':(exclude)tests/run-all.sh' | sed -n 's#^tests/\(.*\)$#\1#p'
}

suites_matching() {
  local queue="$WORK/helper-queue" seen="$WORK/helper-seen" path base re
  suites_naming "$1"
  helpers_naming "$1" >"$queue"
  : >"$seen"
  while [ -s "$queue" ]; do
    path="$(sed -n 1p "$queue")"
    sed '1d' "$queue" >"$queue.rest"
    mv "$queue.rest" "$queue"
    if grep -qxF -- "$path" "$seen"; then continue; fi
    printf '%s\n' "$path" >>"$seen"
    base="$(basename "$path")"
    re="$(word_re "$base")"
    suites_naming "$re"
    helpers_naming "$re" >>"$queue"
  done
}

is_prose() {
  case "$1" in
    docs/* | changelog.d/* | openspec/changes/*) return 0 ;;
    */*) return 1 ;;
    *.md | LICENSE) return 0 ;;
  esac
  return 1
}

is_unread_doc() {
  local rel
  case "$1" in
    claude/skills/tighten/HOOK-INSTALL.md) return 0 ;;
    claude/skills/land/evals/*/graders/*.md)
      rel="${1#claude/skills/land/evals/}"
      [ "$rel" = "${rel%%/*}/graders/${rel##*/}" ] && return 0
      ;;
  esac
  return 1
}

is_shared_path() {
  case "$1" in
    .github/workflows/ci.yml | install.sh | install.ps1 | scripts/install-manifest.sh | bin/team-authority.sh) return 0 ;;
    claude/hooks/*.py | claude/skills/wanderlog/* | claude/skills/backlog/* | claude/skills/tighten/*) return 0 ;;
    *lib*) return 0 ;;
  esac
  return 1
}

is_script() {
  case "$1" in *.sh | *.py | *.mjs) return 0 ;; esac
  [ "$(head -c 2 "$1" 2>/dev/null)" = '#!' ]
}

naming() {
  tracked_grep -lIE -e "$(word_re "$(basename "$1")")" -- . "${NOT_CODE[@]}" | grep -vxF -- "$1" || true
}

is_sourced() {
  local lines
  lines="$(tracked_grep -hIE -e "$(word_re "$(basename "$1")")" -- . "${NOT_CODE[@]}" | grep -E "$SOURCE_LINE" || true)"
  [ -n "$lines" ]
}

suites_of() {
  local f="$1" dir
  suites_matching "$(word_re "$(basename "$f")")" >>"$WORK/found"
  dir="$(dirname "$f")"
  if [ "$dir" != . ]; then suites_matching "$(escape_re "$dir")/$GLOB_TAIL" >>"$WORK/found"; fi
}

record_found() {
  local f="$1"
  sort -u "$WORK/found" >"$WORK/mine"
  cat "$WORK/mine" >>"$WORK/suites"
  note "$f -> $(paste -sd, - <"$WORK/mine")"
}

touched_by_helper() {
  local f="$1" dir
  : >"$WORK/found"
  suites_matching "$(word_re "$(basename "$f")")" >>"$WORK/found"
  dir="$(dirname "$f")"
  if [ "$dir" != tests ]; then suites_matching "$(escape_re "$dir")/$GLOB_TAIL" >>"$WORK/found"; fi
  if [ ! -s "$WORK/found" ]; then full "$f is named by no suite, so nothing says what uses it"; fi
  record_found "$f"
}

sourced_outside_tree() {
  local lines
  lines="$(tracked_grep -hIE -e "$(word_re "$(basename "$1")")" -- . "${NOT_CODE[@]}" ":(exclude)${REVIEW_EVAL_TREE%/}" | grep -E "$SOURCE_LINE" || true)"
  [ -n "$lines" ]
}

touched_by_tree() {
  local queue="$WORK/tree-queue" seen="$WORK/tree-seen" x r
  : >"$WORK/found"
  : >"$seen"
  printf '%s\n' "$1" >"$queue"
  while [ -s "$queue" ]; do
    x="$(sed -n 1p "$queue")"
    sed '1d' "$queue" >"$queue.rest"
    mv "$queue.rest" "$queue"
    if grep -qxF -- "$x" "$seen"; then continue; fi
    printf '%s\n' "$x" >>"$seen"
    if sourced_outside_tree "$x"; then full "$x is sourced by a file outside $REVIEW_EVAL_TREE"; fi
    suites_of "$x" >>"$WORK/found"
    while IFS= read -r r; do
      case "$r" in
        "$REVIEW_EVAL_TREE"*) printf '%s\n' "$r" >>"$queue" ;;
        *)
          if [ -z "$r" ] || ! is_script "$r" || is_sourced "$r"; then continue; fi
          suites_of "$r" >>"$WORK/found"
          ;;
      esac
    done < <(naming "$x")
    tracked_grep -lIE -e "$(basename "$(dirname "$x")")/$GLOB_TAIL" -- "${REVIEW_EVAL_TREE%/}" >>"$queue"
  done
  if [ ! -s "$WORK/found" ]; then full "$1 is named by no suite, so nothing says what exercises it"; fi
  record_found "$1"
}

touched_by_code() {
  local f="$1" r
  : >"$WORK/found"
  case "$f" in .github/workflows/*) echo "$WORKFLOW_SUITE" >>"$WORK/found" ;; esac
  suites_of "$f"
  while IFS= read -r r; do
    if [ -z "$r" ] || ! is_script "$r" || is_sourced "$r"; then continue; fi
    suites_of "$r"
  done < <(naming "$f")
  if [ ! -s "$WORK/found" ]; then full "$f is named by no suite, so nothing says what exercises it"; fi
  record_found "$f"
}

touched_by_prose() {
  local p="$1" names
  names="$(suites_matching "$(word_re "$p")")"
  if [ -z "$names" ]; then note "$p -> no suite names it"; return 0; fi
  printf '%s\n' "$names" >>"$WORK/suites"
  note "$p -> $(printf '%s\n' "$names" | paste -sd, -)"
}

classify() {
  local p="$1" rel
  case "$p" in
    tests/*)
      rel="${p#tests/}"
      case "$rel" in
        */*) touched_by_helper "$p" ;;
        *_test.sh) printf '%s\n' "$rel" >>"$WORK/suites"; note "$p -> $rel" ;;
        run-all.sh | isolation*.sh | stub_lib.sh | stub_shim.c) full "$p is the test runner, its isolation shards or the stub shim it builds" ;;
        *) touched_by_helper "$p" ;;
      esac
      return 0
      ;;
  esac
  if is_prose "$p" || is_unread_doc "$p"; then touched_by_prose "$p"; return 0; fi
  case "$p" in "$REVIEW_EVAL_TREE"*) touched_by_tree "$p"; return 0 ;; esac
  if is_shared_path "$p"; then full "$p is shared code"; fi
  if is_sourced "$p"; then full "$p is sourced by other files"; fi
  touched_by_code "$p"
}

shard_map() {
  local iso=tests/isolation-suites.sh count timed shards k name
  if [ ! -f "$iso" ]; then return 0; fi
  count="$(bash "$iso" --shard-count)"
  timed="$(bash "$iso" --timed-shard)"
  shards="$(bash "$iso" --shards)"
  k=1
  while [ "$k" -le "$count" ]; do
    name="$(printf '%s\n' "$shards" | sed -n "${k}p")"
    bash "$iso" --shard "$k" | sed "s#^tests/#$name #"
    if [ "$k" = "$timed" ]; then bash "$iso" --timed | sed "s#^tests/#$name #"; fi
    k=$((k + 1))
  done
}

through_shards() {
  local name shard
  while IFS= read -r name; do
    shard="$(awk -v s="$name" '$2 == s { print $1; exit }' "$WORK/shards")"
    printf '%s\n' "${shard:-$name}"
  done <"$WORK/suites"
}

existing() {
  local name
  while IFS= read -r name; do
    if [ -f "tests/$name" ]; then printf '%s\n' "$name"; fi
  done
}

main() {
  local root p list
  case "${1:-}" in
    '') ;;
    -h | --help) usage; return 0 ;;
    *) usage >&2; return 2 ;;
  esac
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "ci-touched-suites: not inside a git checkout" >&2; return 3; }
  cd "$root"
  WORK="$(mktemp -d)"
  trap cleanup EXIT
  { sort -u | grep . || true; } >"$WORK/changed"
  if [ ! -s "$WORK/changed" ]; then full "no changed files were given"; fi
  while IFS= read -r p; do
    if ! [[ "$p" =~ $SAFE_PATH ]]; then full "a changed path has a character outside letters, digits and _ . / @ + -"; fi
  done <"$WORK/changed"
  : >"$WORK/suites"
  while IFS= read -r p; do
    classify "$p"
  done <"$WORK/changed"
  printf '%s\n' "$SMOKE" >>"$WORK/suites"
  shard_map >"$WORK/shards"
  list="$(through_shards | existing | sort -u | paste -sd, -)"
  check_grep
  if [ -z "$list" ]; then full "no suite file exists for the change"; fi
  note "run $list"
  echo "$list"
}

main "$@"
