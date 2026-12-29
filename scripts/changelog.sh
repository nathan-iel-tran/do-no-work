#!/bin/bash
set -euo pipefail

TYPES="feat fix docs chore"
NAME_RE='^(feat|fix|docs|chore)-[0-9]+\.md$'

usage() {
  cat <<'USAGE'
Usage: scripts/changelog.sh next <feat|fix|docs|chore>
       scripts/changelog.sh check
       scripts/changelog.sh compile [--version vX.Y.Z]
Changelog fragments: one changelog.d/<type-N>.md per PR, merged into CHANGELOG.md at release.
USAGE
}

root() {
  git rev-parse --show-toplevel 2>/dev/null && return 0
  if [ -d changelog.d ] || [ -f CHANGELOG.md ]; then pwd; return 0; fi
  echo "changelog.sh: $(pwd) is not in a git repo and holds no changelog.d or CHANGELOG.md; run it from the repo" >&2
  return 1
}

fragments() {
  local f
  for f in changelog.d/*.md; do
    [ -e "$f" ] || continue
    [ "${f##*/}" = README.md ] && continue
    echo "$f"
  done
}

sibling_ids() {
  local worktrees refs dir inside
  if ! inside="$(git rev-parse --is-inside-work-tree 2>&1)"; then
    case "$inside" in
      *"not a git repository"*) return 0 ;;
      *) printf '%s\n' "$inside" >&2; return 1 ;;
    esac
  fi
  [ "$inside" = true ] || return 0
  worktrees="$(git worktree list --porcelain)" || return 1
  refs="$(git for-each-ref --format='%(refname)' refs/heads refs/remotes/origin)" || return 1
  while IFS= read -r dir; do
    [ -d "$dir/changelog.d" ] || continue
    printf '%s\n' "$dir"/changelog.d/*.md
  done < <(printf '%s\n' "$worktrees" | sed -n 's/^worktree //p') |
    sed -nE 's#.*/((feat|fix|docs|chore)-[0-9]+)\.md$#\1#p'
  printf '%s\n' "$refs" | sed -nE 's#^refs/(heads|remotes/origin)/((feat|fix|docs|chore)-[0-9]+)(-.*)?$#\2#p'
  return 0
}

used_ids() {
  local siblings
  siblings="$(sibling_ids)" || return 1
  { grep -oE '(feat|fix|docs|chore)-[0-9]+' CHANGELOG.md 2>/dev/null || true
    fragments | sed -E 's#.*/##; s#\.md$##'
    printf '%s\n' "$siblings"
  } | sort -u
}

cmd_next() {
  local type="${1:-}" max ids
  case " $TYPES " in *" $type "*) ;; *) echo "unknown type: $type" >&2; return 2 ;; esac
  ids="$(used_ids)" || return 1
  max="$(printf '%s\n' "$ids" | grep -E "^$type-[0-9]+$" | sed -E 's/.*-//' | sort -n | tail -1 || true)"
  echo "$type-$(( ${max:-0} + 1 ))"
}

fragment_problems() {
  local f base id line nonempty=0 newlines=0 released
  released="$(grep -oE '^- (feat|fix|docs|chore)-[0-9]+:' CHANGELOG.md 2>/dev/null || true)"
  released=$'\n'"$released"$'\n'
  while IFS= read -r f; do
    base="${f##*/}"
    if ! [[ "$base" =~ $NAME_RE ]]; then printf '%s: bad filename\n' "$f"; continue; fi
    id="${base%.md}"
    nonempty=0 newlines=0
    while :; do
      if IFS= read -r line; then
        newlines=$((newlines + 1))
        if [ -n "$line" ]; then nonempty=$((nonempty + 1)); fi
      else
        if [ -n "$line" ]; then nonempty=$((nonempty + 1)); fi
        break
      fi
    done < "$f"
    if [ "$nonempty" -ne 1 ] || [ "$newlines" -gt 1 ]; then printf '%s: must be exactly one non-empty line\n' "$f"; fi
    case "$released" in *$'\n'"- $id:"$'\n'*) printf '%s: %s already in CHANGELOG.md\n' "$f" "$id" ;; esac
  done < <(fragments)
}

duplicate_problems() {
  fragments | sed -E 's#.*/##; s#\.md$##' | sort | uniq -d | sed 's/^/duplicate fragment ID: /'
}

cmd_check() {
  local problems dups
  problems="$(fragment_problems)"
  dups="$(duplicate_problems)"
  if [ -n "$dups" ]; then problems+="${problems:+$'\n'}$dups"; fi
  if [ -n "$problems" ]; then
    printf '%s\n' "$problems" >&2
    return 1
  fi
  echo "changelog fragments ok"
}

sorted_lines() {
  local f base type n order text line
  while IFS= read -r f; do
    base="${f##*/}"
    base="${base%.md}"
    type="${base%-*}"
    n="${base##*-}"
    case "$type" in feat) order=1 ;; fix) order=2 ;; docs) order=3 ;; *) order=4 ;; esac
    text=""
    while IFS= read -r line || [ -n "$line" ]; do
      if [ -n "$line" ]; then text="$line"; break; fi
    done < "$f"
    printf '%s %s - %s: %s\n' "$order" "$n" "$base" "$text"
  done < <(fragments) | sort -k1,1n -k2,2n | sed -E 's/^[0-9]+ [0-9]+ - /- /'
  return 0
}

insert_after_line() {
  local lineno="$1" text="$2" out
  out="$(mktemp)"
  { head -n "$lineno" CHANGELOG.md; printf '%s\n' "$text"; tail -n +"$((lineno + 1))" CHANGELOG.md; } > "$out"
  mv "$out" CHANGELOG.md
}

ensure_unreleased() {
  grep -q '^## Unreleased' CHANGELOG.md 2>/dev/null && return 0
  [ -f CHANGELOG.md ] || printf '# Changelog\n' > CHANGELOG.md
  insert_after_line "$(grep -n -m1 '^# ' CHANGELOG.md | cut -d: -f1 || echo 0)" $'\n## Unreleased'
}

heading_line() {
  local version="${1:-}"
  if [ -n "$version" ]; then
    printf '## %s - %s\n' "$version" "$(date '+%-d %b %Y')"
  fi
}

remove_fragments() {
  local f trash="${TRASH_DIR:-$HOME/.trash}"
  while IFS= read -r f; do
    if git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
      git rm -q -f "$f"
    else
      mkdir -p "$trash"
      mv "$f" "$trash/$(basename "$f").$$"
    fi
  done < <(fragments)
}

cmd_compile() {
  local version="" lines target
  if [ "${1:-}" = "--version" ]; then version="${2:?--version needs a value}"; fi
  lines="$(sorted_lines)"
  if [ -z "$lines" ]; then echo "no fragments to compile"; return 0; fi
  cmd_check >/dev/null
  ensure_unreleased
  target="$(grep -n -m1 '^## Unreleased' CHANGELOG.md | cut -d: -f1)"
  if [ -n "$version" ]; then
    insert_after_line "$target" $'\n'"$(heading_line "$version")"
    target=$((target + 2))
  fi
  insert_after_line "$target" "$lines"
  remove_fragments
  echo "compiled $(printf '%s\n' "$lines" | wc -l | tr -d ' ') fragment(s) into CHANGELOG.md"
}

main() {
  local top
  case "${1:-}" in -h|--help) usage; return 0 ;; esac
  top="$(root)" || return 1
  cd "$top"
  case "${1:-}" in
    next) shift; cmd_next "$@" ;;
    check) cmd_check ;;
    compile) shift; cmd_compile "$@" ;;
    -h|--help) usage; return 0 ;;
    *) usage >&2; return 2 ;;
  esac
}

main "$@"
