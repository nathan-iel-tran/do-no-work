#!/bin/bash

fake_repo_dir() { printf '%s/remotes/o__%s.git' "$FAKE" "$1"; }

fake_repo_view() {
  [ ! -f "$G/fail_view" ] || die "gh: HTTP 502"
  [ ! -f "$G/plant_on_view" ] || eval "$(cat "$G/plant_on_view")"
  jq -nc --arg u "$(fake_repo_dir "${1#o/}")" '{url: $u}'
}

fake_repo_api() {
  local full="$1" path="${1%%\?*}" rp r name ref file
  case "$path" in
    repos/o/*/commits/*)
      [ ! -f "$G/fail_commit" ] || die "gh: HTTP 502"
      [ ! -f "$G/bad_sha" ] || { echo '{"sha":"not-a-sha"}'; return 0; }
      rp="${path#repos/o/}"
      r="$(fake_repo_dir "${rp%%/*}")"
      if [ -f "$G/blob_sha" ]; then
        git --git-dir="$r" config uploadpack.allowAnySHA1InWant true
        jq -nc --arg s "$(git --git-dir="$r" rev-parse main:.claude/team.json)" '{sha: $s}'
        return 0
      fi
      ref="${path##*/commits/}"
      case "$ref" in heads/*) ref="refs/$ref" ;; esac
      jq -nc --arg s "$(git --git-dir="$r" rev-parse "$ref")" '{sha: $s}'
      ;;
    repos/o/*/contents/.github/workflows/review.yml) return 1 ;;
    repos/o/*/contents/*)
      [ ! -f "$G/fail_contents" ] || die "gh: HTTP 500"
      case "$path" in *.pre-commit-config.yaml) [ ! -f "$G/fail_precommit" ] || die "gh: HTTP 500" ;; esac
      rp="${path#repos/o/}"
      name="${rp%%/*}"
      r="$(fake_repo_dir "$name")"
      file="${path#*/contents/}"
      ref="${full#*\?ref=}"
      git --git-dir="$r" cat-file -t "$ref:$file" >/dev/null 2>&1 || die "gh: Not Found (HTTP 404)"
      if [ "$(git --git-dir="$r" cat-file -t "$ref:$file")" = tree ]; then
        git --git-dir="$r" ls-tree "$ref:$file" | awk -F'[ \t]' -v d="$file" '{ t = ($1 == "120000") ? "symlink" : ($2 == "tree") ? "dir" : "file"; p = (d == "") ? $4 : d "/" $4; printf "%s\t%s\n", p, t }' | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {path: .[0], type: .[1]})'
      else
        git --git-dir="$r" show "$ref:$file"
      fi
      ;;
    repos/o/*)
      case "${path#repos/o/}" in */*) return 1 ;; esac
      [ ! -f "$G/fail_repo" ] || die "gh: HTTP 502"
      [ ! -f "$G/no_branch" ] || { echo '{}'; return 0; }
      r="$(fake_repo_dir "${path#repos/o/}")"
      jq -nc --arg b "$(git --git-dir="$r" symbolic-ref HEAD | sed 's#^refs/heads/##')" '{default_branch: $b}'
      ;;
    *) return 1 ;;
  esac
}
