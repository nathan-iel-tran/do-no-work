#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/git.sh"

blob_is_binary() {
  local n
  n=$(cr_git cat-file blob "$1" 2> /dev/null | head -c 8000 | LC_ALL=C tr -cd '\000' | wc -c) || true
  [ $((n + 0)) -gt 0 ]
}

changed_files_json() {
  local base="$1" head="$2" dir meta m_old m_new sha_old sha_new status path bin
  dir=$(mktemp -d)
  cr_git diff --raw --no-abbrev --no-renames --no-ext-diff --no-textconv "$base...$head" > "$dir/raw" || return 1
  if [ -n "${3:-}" ]; then
    printf '%s' "$3" > "$dir/changes.json"
  else
    diff_changes_json "$base" "$head" > "$dir/changes.json" || return 1
  fi
  : > "$dir/meta"
  while IFS=$'\t' read -r meta path; do
    read -r m_old m_new sha_old sha_new status <<< "${meta#:}"
    bin=0
    if [ "$status" = D ]; then
      blob_is_binary "$sha_old" && bin=1
    else
      blob_is_binary "$sha_new" && bin=1
    fi
    printf '%s\t%s\t%s\t%s\n' "$path" "$m_old" "$m_new" "$bin" >> "$dir/meta"
  done < "$dir/raw"
  jq -n -R --rawfile meta "$dir/meta" --slurpfile ch "$dir/changes.json" '
    $ch[0] as $c
    | [$meta | split("\n") | .[] | select(length > 0) | split("\t")
       | . as $m
       | ($c[$m[0]] // []) as $e
       | {path: $m[0], mode_old: $m[1], mode_new: $m[2], binary: ($m[3] == "1"),
          added: ($e | map(select(.[0] == "+")) | length),
          deleted: ($e | map(select(.[0] == "-")) | length)}]'
  rm -rf "$dir"
}

diff_ranges_json() {
  cr_git diff --unified=0 --text --no-renames --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ "$1...$2" |
    awk '
      /^diff --git / { inhdr = 1; path = ""; oldp = ""; next }
      inhdr && /^--- a\// { oldp = substr($0, 7); sub(/\t.*$/, "", oldp); next }
      inhdr && /^--- \/dev\/null/ { oldp = ""; next }
      inhdr && /^\+\+\+ \/dev\/null/ { if (oldp != "") print oldp "\t0\t2147483647"; path = ""; next }
      inhdr && /^\+\+\+ b\// { path = substr($0, 7); sub(/\t.*$/, "", path); next }
      /^@@ / {
        inhdr = 0
        if (path == "") next
        s = $0; sub(/^@@ -[0-9,]+ \+/, "", s); sub(/ @@.*$/, "", s)
        n = split(s, a, ","); c = a[1] + 0; d = (n > 1) ? a[2] + 0 : 1
        if (d == 0) print path "\t" c "\t" c + 1
        else print path "\t" c "\t" c + d - 1
      }' |
    jq -R -n '
      [inputs | split("\t") | {path: .[0], range: [(.[1] | tonumber), (.[2] | tonumber)]}]
      | group_by(.path) | map({key: .[0].path, value: map(.range)}) | from_entries'
}

diff_changes_json() {
  cr_git diff --unified=0 --text --no-renames --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ "$1...$2" |
    jq -R -s -c -L "$CR_LIB_DIR" 'include "diff-parse"; parse_diff(false) | .entries'
}

exec_log_analyze() {
  local f="$1" ws="$2" out
  if [ ! -s "$f" ]; then
    echo '{"state":"missing","reads":[],"greps":[],"shown":{},"headers":[]}'
    return 0
  fi
  if out=$(jq -c -L "$CR_LIB_DIR" --arg ws "$ws" -f "$CR_LIB_DIR/exec-log.jq" "$f" 2> /dev/null); then
    printf '%s\n' "$out"
    return 0
  fi
  echo '{"state":"unparseable","reads":[],"greps":[],"shown":{},"headers":[]}'
}

exec_facts_load() {
  local f="$1" out
  if [ ! -s "$f" ]; then
    echo '{"state":"missing","reads":[],"greps":[],"shown":{},"headers":[]}'
    return 0
  fi
  if out=$(jq -c '
      if type == "object"
        and (.state | IN("ok", "unfinished", "missing", "unparseable"))
        and (.reads | type) == "array" and (.greps | type) == "array"
        and (.headers | type) == "array" and (.shown | type) == "object"
      then {state, reads, greps, shown, headers} else error("malformed execution facts") end' "$f" 2> /dev/null); then
    printf '%s\n' "$out"
    return 0
  fi
  echo '{"state":"unparseable","reads":[],"greps":[],"shown":{},"headers":[]}'
}

ledger_build() {
  local dir
  dir=$(mktemp -d)
  printf '%s' "$1" > "$dir/files.json"
  printf '%s' "$2" > "$dir/exec.json"
  printf '%s' "$3" > "$dir/findings.json"
  printf '%s' "$4" > "$dir/errors.json"
  printf '%s' "$5" > "$dir/policy.json"
  printf '%s' "${11:-}" > "$dir/changes.json"
  [ -s "$dir/changes.json" ] || echo '{}' > "$dir/changes.json"
  jq -n -c -f "$CR_LIB_DIR/ledger.jq" \
    --slurpfile files "$dir/files.json" --slurpfile exec "$dir/exec.json" --slurpfile changes "$dir/changes.json" \
    --slurpfile findings "$dir/findings.json" --slurpfile errors "$dir/errors.json" \
    --slurpfile policy "$dir/policy.json" \
    --arg summary "$6" --arg repo "$7" --argjson pr "$8" --arg head "$9" --arg base "${10}"
  rm -rf "$dir"
}
