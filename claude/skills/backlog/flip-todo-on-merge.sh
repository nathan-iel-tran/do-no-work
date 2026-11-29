#!/bin/bash
set -euo pipefail

log() { echo "[flip-todo] $*" >&2; }
die() { echo "[flip-todo] ERROR: $*" >&2; exit 1; }

usage() {
  cat >&2 <<'USAGE'
flip-todo-on-merge.sh - flip the matching open TODO.md checkbox to [x] when a PR merges.
Usage:
  ./flip-todo-on-merge.sh [PR_NUMBER] [--dry-run]
  echo '{"tool":"Bash","tool_input":{"command":"gh pr merge 154 --merge"}}' | ./flip-todo-on-merge.sh [--dry-run]
PostToolUse hook: reads stdin JSON; falls back to the CLI arg, then to the most recent merged PR.
Lines the merged PR itself added to TODO.md are never flipped; if the PR diff cannot be read, nothing is flipped.
USAGE
  exit 1
}

DRY_RUN=false
PR_NUMBER=""
ALL_IDS=""
WORK_DIR=""

cleanup() { [[ -z "$WORK_DIR" ]] || rm -rf "$WORK_DIR"; }
trap cleanup EXIT

parse_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run) DRY_RUN=true ;;
      --help|-h) usage ;;
      [0-9]*) PR_NUMBER="$arg" ;;
      *) die "Unknown argument: $arg" ;;
    esac
  done
}

pr_from_stdin() {
  local json=""
  [[ -t 0 ]] && return 0
  IFS= read -r -t 2 json 2>/dev/null || true
  [[ -n "$json" ]] || return 0
  printf '%s\n' "$json" | sed -nE 's/.*gh pr merge[[:space:]]+([0-9]+).*/\1/p' | head -1
}

resolve_pr_number() {
  if [[ -z "$PR_NUMBER" ]]; then
    PR_NUMBER="$(pr_from_stdin)"
    [[ -z "$PR_NUMBER" ]] || log "Detected PR #${PR_NUMBER} from hook stdin."
  fi
  [[ -z "$PR_NUMBER" ]] || return 0
  log "No PR number provided or detected. Querying most recently merged PR..."
  PR_NUMBER=$(gh pr list --state merged --limit 1 --json number --jq '.[0].number' 2>/dev/null || true)
  [[ -n "$PR_NUMBER" ]] || die "Could not determine PR number. Pass it as an argument or run from a hook."
  log "Using most recently merged PR: #${PR_NUMBER}"
}

is_change_id() {
  [[ "$1" =~ ^[a-z]+-[0-9]+$ ]]
}

words_of() {
  printf '%s\n' "$1" | tr -c 'A-Za-z0-9_-' ' '
}

add_id() {
  [[ -n "$1" ]] || return 0
  case " ${ALL_IDS} " in *" $1 "*) return 0 ;; esac
  ALL_IDS="${ALL_IDS} $1"
}

add_bracket_ids() {
  local word
  for word in $(printf '%s\n' "$1" | grep -oE '\[[a-z]+-[0-9]+\]' | tr -d '[]' || true); do
    add_id "$word"
  done
}

add_branch_id() {
  local id
  id=$(printf '%s\n' "$1" | sed -nE 's/^([a-z]+-[0-9]+)(-.*)?$/\1/p')
  add_id "$id"
}

add_bare_ids() {
  local word
  for word in $(words_of "$1"); do
    if is_change_id "$word"; then add_id "$word"; fi
  done
}

collect_ids() {
  add_bracket_ids "$1"
  add_branch_id "$2"
  [[ -n "${ALL_IDS// /}" ]] || add_bare_ids "$1"
  ALL_IDS="${ALL_IDS# }"
}

added_todo_lines() {
  gh pr diff "$PR_NUMBER" | awk '
    /^diff --git / { intodo = ($NF == "b/TODO.md"); next }
    intodo && /^\+- \[ \]/ { sub(/^\+- \[ \] ?/, ""); print }
  '
}

apply_flips() {
  local added_file="$1" events_file="$2" out_file="$3"
  awk -v ids="$ALL_IDS" -v addedfile="$added_file" -v events="$events_file" '
    BEGIN {
      while ((getline line < addedfile) > 0) added[line] = 1
      n = split(ids, idlist, " ")
    }
    function mentions(text, id,    re) {
      re = "(^|[^[:alnum:]_])" id "([^[:alnum:]_]|$)"
      return text ~ re
    }
    function hit(text,    i) {
      for (i = 1; i <= n; i++) if (mentions(text, idlist[i])) return idlist[i]
      return ""
    }
    {
      id = hit($0)
      if (id == "") { print; next }
      if ($0 ~ /^- \[x\]/) { print "done " id > events; print; next }
      if ($0 !~ /^- \[ \]/) { print; next }
      body = $0
      sub(/^- \[ \] ?/, "", body)
      if (body in added) { print "added " NR " " id > events; print; next }
      print "flip " NR " " id > events
      sub(/^- \[ \]/, "- [x]")
      print
    }
  ' "$TODO_FILE" > "$out_file"
}

count_events() {
  local n
  n=$(grep -c "^$1 " "$2" || true)
  echo "${n:-0}"
}

report() {
  local events="$1" mode="LIVE"
  [[ "$DRY_RUN" == "true" ]] && mode="DRY-RUN (no changes written)"
  local line
  while IFS= read -r line; do
    case "$line" in
      "flip "*) log "$([[ "$DRY_RUN" == "true" ]] && echo "[DRY-RUN] Would flip" || echo "Flipped") line ${line#flip }" ;;
      "added "*) log "Skipped line added by PR #${PR_NUMBER}: ${line#added }" ;;
    esac
  done < "$events"
  echo ""
  echo "[flip-todo] === Summary for PR #${PR_NUMBER} ==="
  echo "[flip-todo] Change-IDs scanned : ${ALL_IDS}"
  echo "[flip-todo] Mode              : ${mode}"
  echo "[flip-todo] Lines flipped      : $(count_events flip "$events")"
  echo "[flip-todo] Skipped (added by PR): $(count_events added "$events")"
  echo "[flip-todo] Already done       : $(count_events "done" "$events")"
  echo "[flip-todo] TODO.md            : ${TODO_FILE}"
}

main() {
  parse_args "$@"
  git rev-parse --show-toplevel &>/dev/null || die "Not inside a git repository. Run from within a repo."
  TODO_FILE="$(git rev-parse --show-toplevel)/TODO.md"
  if [[ ! -f "$TODO_FILE" ]]; then
    log "No TODO.md found at ${TODO_FILE}. Nothing to flip."
    exit 0
  fi

  resolve_pr_number
  log "Fetching PR #${PR_NUMBER} metadata..."
  local pr_json title branch
  pr_json=$(gh pr view "$PR_NUMBER" --json title,headRefName,number 2>/dev/null) \
    || die "Failed to fetch PR #${PR_NUMBER}. Check the number and gh auth."
  title=$(printf '%s' "$pr_json" | jq -r '.title')
  branch=$(printf '%s' "$pr_json" | jq -r '.headRefName')
  log "PR title : ${title}"
  log "PR branch: ${branch}"

  collect_ids "$title" "$branch"
  if [[ -z "$ALL_IDS" ]]; then
    log "No change-IDs found in PR #${PR_NUMBER} title or branch. Nothing to flip."
    exit 0
  fi
  log "Change-IDs found: ${ALL_IDS}"

  local work added events out
  work="$(mktemp -d)"
  WORK_DIR="$work"
  added="$work/added" events="$work/events" out="$work/todo"
  : > "$events"
  if ! added_todo_lines > "$added" 2> "$work/err"; then
    log "gh pr diff #${PR_NUMBER} failed ($(tr '\n' ' ' < "$work/err")); nothing flipped."
    exit 0
  fi
  apply_flips "$added" "$events" "$out"
  [[ "$DRY_RUN" == "true" ]] || cat "$out" > "$TODO_FILE"
  report "$events"
}

main "$@"
