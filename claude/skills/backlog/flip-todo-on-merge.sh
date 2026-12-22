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
PostToolUse hook: with no PR_NUMBER, reads the gh pr merge command (and its -R) from the hook JSON on stdin.
With no PR number, or a -R naming another repo than origin, nothing is flipped.
A line flips only when the change ID is its leading tag (the first token after the checkbox) and is not
followed by follow-up, follow-ups or evidence. Lines the merged PR itself added to TODO.md are never
flipped; if the PR diff cannot be read, nothing is flipped.
USAGE
  exit 1
}

DRY_RUN=false
PR_NUMBER=""
PR_REPO=""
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

merge_command_from_stdin() {
  local json=""
  [[ -t 0 ]] && return 0
  IFS= read -r -t 2 json 2>/dev/null || true
  [[ -n "$json" ]] || return 0
  printf '%s\n' "$json" | jq -r '.tool_input.command // empty' \
    || log "Hook stdin is not JSON; nothing to flip."
}

parse_merge_command() {
  local cmd="$1"
  PR_NUMBER=$(printf '%s\n' "$cmd" | sed -nE 's/.*gh pr merge[[:space:]]+([0-9]+).*/\1/p' | head -1)
  PR_REPO=$(printf '%s\n' "$cmd" | sed -nE 's/.*gh pr merge[[:space:]].*(-R|--repo)[[:space:]=]+([^[:space:];&|]+).*/\2/p' | head -1)
}

origin_repo() {
  git remote get-url origin 2>/dev/null | sed -E 's#\.git$##; s#.*[:/]([^/:]+/[^/]+)$#\1#'
}

resolve_pr_number() {
  [[ -n "$PR_NUMBER" ]] || parse_merge_command "$(merge_command_from_stdin)"
  if [[ -z "$PR_NUMBER" ]]; then
    log "No PR number given or found in a gh pr merge command. Nothing to flip."
    exit 0
  fi
  [[ -n "$PR_REPO" ]] || return 0
  local here
  here="$(origin_repo)"
  if [[ "$(printf '%s' "$PR_REPO" | tr 'A-Z' 'a-z')" != "$(printf '%s' "$here" | tr 'A-Z' 'a-z')" ]]; then
    log "PR #${PR_NUMBER} is in ${PR_REPO}, not this repo (${here:-no origin}). Nothing to flip."
    exit 0
  fi
}

gh_pr() {
  local sub="$1"
  shift
  if [[ -n "$PR_REPO" ]]; then
    gh pr "$sub" "$PR_NUMBER" -R "$PR_REPO" "$@"
  else
    gh pr "$sub" "$PR_NUMBER" "$@"
  fi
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
  gh_pr diff | awk '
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
    function leads(text, id,    re) {
      re = "^" id "([^[:alnum:]_]|$)"
      return text ~ re
    }
    function hit(text,    i) {
      for (i = 1; i <= n; i++) if (leads(text, idlist[i])) return idlist[i]
      return ""
    }
    function followup(text, id,    re) {
      re = "^" id "[[:space:]:,]*(follow-ups?|evidence)([^[:alnum:]_]|$)"
      return tolower(text) ~ re
    }
    {
      if ($0 !~ /^- \[[ x]\]/) { print; next }
      body = $0
      sub(/^- \[[ x]\] ?/, "", body)
      id = hit(body)
      if (id == "") { print; next }
      if ($0 ~ /^- \[x\]/) { print "done " id > events; print; next }
      if (followup(body, id)) { print "followup " NR " " id > events; print; next }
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
      "followup "*) log "Skipped follow-up/evidence line: ${line#followup }" ;;
    esac
  done < "$events"
  echo ""
  echo "[flip-todo] === Summary for PR #${PR_NUMBER} ==="
  echo "[flip-todo] Change-IDs scanned : ${ALL_IDS}"
  echo "[flip-todo] Mode              : ${mode}"
  echo "[flip-todo] Lines flipped      : $(count_events flip "$events")"
  echo "[flip-todo] Skipped (added by PR): $(count_events added "$events")"
  echo "[flip-todo] Skipped (follow-up/evidence): $(count_events followup "$events")"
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
  pr_json=$(gh_pr view --json title,headRefName,number 2>/dev/null) \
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
