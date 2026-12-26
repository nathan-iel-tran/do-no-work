#!/bin/bash
set -euo pipefail

WORKFLOW=.github/workflows/comment-check.yml
LABEL=comments-ok
FILES="check-comments.sh comment-scan.awk"
RAW_URL=https://raw.githubusercontent.com
FETCH_SECS=20

usage() {
  cat <<'USAGE'
Usage: scripts/comment-check.sh [BASE]
Runs the comment rule CI runs on a PR, before the push.
It reads .github/workflows/comment-check.yml at the pushed commit (PRE_COMMIT_TO_REF, else HEAD), takes the
checker repository from its `uses:` line and the checker commit from its `ref:` input (else the `uses:` SHA),
fetches scripts/check-comments.sh and scripts/comment-scan.awk at that SHA once into
~/.cache/do-no-work/comment-check, and runs the checker on BASE...pushed commit (BASE defaults to origin/HEAD).
A finding blocks the push unless the branch's one open PR carries the comments-ok label.
Exit 0: clean, overridden, or no comment-check workflow. Exit 1: findings. Exit 2: an error.
USAGE
}

die() {
  echo "comment-check: $*" >&2
  exit 2
}

resolve() {
  git rev-parse --verify -q "$1^{commit}" || die "cannot resolve $1 to a commit"
}

default_base() {
  git symbolic-ref --short -q refs/remotes/origin/HEAD || die "no BASE given and no origin/HEAD ref to default to (git remote set-head origin -a sets it)"
}

cache_root() {
  if [ -n "${XDG_CACHE_HOME:-}" ]; then
    echo "$XDG_CACHE_HOME/do-no-work/comment-check"
    return 0
  fi
  [ -n "${HOME:-}" ] || die "neither XDG_CACHE_HOME nor HOME is set, so the checker has nowhere to be cached"
  echo "$HOME/.cache/do-no-work/comment-check"
}

pin_of() {
  local text line l repo uses_ref with_ref="" ref_re re='uses:[[:space:]]*([A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9_.-]+)/\.github/workflows/comment-check\.yml@([^[:space:]#"]*)' sha_re='^[0-9a-f]{40}$'
  ref_re="^[[:space:]]+ref:[[:space:]]*[\"']?([^[:space:]#\"']*)"
  text="$(git show "$1:$WORKFLOW")" || die "cannot read $WORKFLOW at $1"
  line="$(grep -m 1 -E 'uses:.*/\.github/workflows/comment-check\.yml@' <<<"$text")" || line=""
  [ -n "$line" ] || die "$WORKFLOW has no 'uses: <owner>/<repo>/.github/workflows/comment-check.yml@<sha>' line"
  [[ "$line" =~ $re ]] || die "cannot read the checker's repository and ref from: $line"
  repo="${BASH_REMATCH[1]}"
  uses_ref="${BASH_REMATCH[2]}"
  case "$repo" in */. | */..) die "the checker's repository '$repo' is not a repository name" ;; esac
  [[ "$uses_ref" =~ $sha_re ]] || die "$WORKFLOW pins the checker at '$uses_ref', not a 40-hex commit SHA, so it cannot be cached by name"
  while IFS= read -r l; do
    if [[ "$l" =~ $ref_re ]]; then
      with_ref="${BASH_REMATCH[1]}"
      break
    fi
  done <<<"$text"
  if [ -n "$with_ref" ]; then
    [[ "$with_ref" =~ $sha_re ]] || die "$WORKFLOW loads the checker scripts at 'ref: $with_ref', not a 40-hex commit SHA, so it cannot be cached by name"
  fi
  echo "$repo ${with_ref:-$uses_ref}"
}

fetch_checker() {
  local root="$1" repo="$2" sha="$3" dir parent tmp f url err
  dir="$root/$repo/$sha"
  parent="$(dirname "$dir")"
  if [ -s "$dir/check-comments.sh" ] && [ -s "$dir/comment-scan.awk" ]; then
    echo "$dir"
    return 0
  fi
  command -v curl >/dev/null 2>&1 || die "curl is not installed, so the checker at $sha cannot be fetched"
  mkdir -p "$parent" || die "cannot create $parent"
  tmp="$(mktemp -d "$parent/.fetch.XXXXXX")" || die "cannot create a temporary directory in $parent"
  for f in $FILES; do
    url="$RAW_URL/$repo/$sha/scripts/$f"
    err="$(curl -fsSL --max-time "$FETCH_SECS" -o "$tmp/$f" "$url" 2>&1)" || {
      rm -rf "$tmp"
      die "cannot fetch $url: $err"
    }
    [ -s "$tmp/$f" ] || {
      rm -rf "$tmp"
      die "$url returned an empty file"
    }
  done
  rm -rf "$dir"
  mv "$tmp" "$dir" || {
    rm -rf "$tmp"
    die "cannot store the checker in $dir"
  }
  echo "$dir"
}

show() {
  sed -E 's/^::error file=([^,]*),line=([0-9]+)::/\1:\2: /' <<<"$1"
}

label_overrides() {
  local branch="$1" out verdict
  if [ -z "$branch" ]; then
    echo "comment-check: no branch name, so the '$LABEL' label cannot be read"
    return 1
  fi
  if ! command -v gh >/dev/null 2>&1; then
    echo "comment-check: gh is not installed, so the '$LABEL' label on the PR for $branch cannot be read"
    return 1
  fi
  out="$(gh pr list --head "$branch" --state open --json labels 2>&1)" || {
    echo "comment-check: cannot read the open PR for $branch, so the '$LABEL' label cannot be read: $out"
    return 1
  }
  verdict="$(jq -r --arg l "$LABEL" 'if length != 1 then "count:\(length)" elif ((.[0].labels | map(.name) | index($l)) != null) then "label" else "plain" end' <<<"$out")" || {
    echo "comment-check: cannot read the PR list for $branch: $out"
    return 1
  }
  case "$verdict" in
    label)
      echo "comment-check: the '$LABEL' label on the PR for $branch overrides the findings above"
      return 0
      ;;
    count:0) echo "comment-check: $branch has no open PR yet, so nothing carries '$LABEL'. Delete the comments, or open the PR and have a human label it." ;;
    plain) echo "comment-check: the open PR for $branch has no '$LABEL' label." ;;
    *) echo "comment-check: more than one open PR has $branch as its head, so its label cannot be trusted." ;;
  esac
  return 1
}

main() {
  local base="${1:-}" pushed branch pin repo sha root dir rc=0 out
  case "$base" in -h | --help)
    usage
    return 0
    ;;
  esac
  cd "$(git rev-parse --show-toplevel)" || die "not inside a git work tree"
  pushed="$(resolve "${PRE_COMMIT_TO_REF:-HEAD}")"
  if ! git cat-file -e "$pushed:$WORKFLOW" 2>/dev/null; then
    echo "comment-check: no $WORKFLOW at ${pushed:0:12}, nothing to run"
    return 0
  fi
  [ -n "$base" ] || base="$(default_base)"
  pin="$(pin_of "$pushed")"
  repo="${pin% *}"
  sha="${pin#* }"
  root="$(cache_root)"
  dir="$(fetch_checker "$root" "$repo" "$sha")"
  out="$(bash "$dir/check-comments.sh" "$base" "$pushed" 2>&1)" || rc=$?
  case "$rc" in
    0)
      echo "comment-check: $out"
      return 0
      ;;
    1) ;;
    *)
      echo "comment-check: the checker at $sha failed with exit $rc:" >&2
      show "$out" >&2
      return 2
      ;;
  esac
  show "$out"
  branch="${PRE_COMMIT_REMOTE_BRANCH:-}"
  branch="${branch#refs/heads/}"
  [ -n "$branch" ] || branch="$(git symbolic-ref --short -q HEAD)" || branch=""
  label_overrides "$branch"
}

main "$@"
