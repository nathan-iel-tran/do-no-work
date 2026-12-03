#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

changed_files_json() {
  git -c core.quotepath=false diff --numstat --no-renames "$1...$2" |
    jq -R -n '
      [inputs | split("\t") | select(length >= 3)
       | {path: (.[2:] | join("\t")),
          added: (if .[0] == "-" then 0 else (.[0] | tonumber) end),
          deleted: (if .[1] == "-" then 0 else (.[1] | tonumber) end),
          binary: (.[0] == "-")}]'
}

diff_ranges_json() {
  git -c core.quotepath=false diff --unified=0 --no-renames --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$1...$2" |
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

exec_log_analyze() {
  local f="$1" ws="$2" out
  if [ ! -s "$f" ]; then
    echo '{"state":"missing","read":[],"greps":[],"diffs":[]}'
    return 0
  fi
  if out=$(jq -c --arg ws "$ws" -f "$CR_LIB_DIR/exec-log.jq" "$f" 2> /dev/null); then
    printf '%s\n' "$out"
    return 0
  fi
  echo '{"state":"unparseable","read":[],"greps":[],"diffs":[]}'
}

ledger_build() {
  local dir
  dir=$(mktemp -d)
  printf '%s' "$1" > "$dir/files.json"
  printf '%s' "$2" > "$dir/exec.json"
  printf '%s' "$3" > "$dir/findings.json"
  printf '%s' "$4" > "$dir/errors.json"
  printf '%s' "$5" > "$dir/policy.json"
  jq -n -c -f "$CR_LIB_DIR/ledger.jq" \
    --slurpfile files "$dir/files.json" --slurpfile exec "$dir/exec.json" \
    --slurpfile findings "$dir/findings.json" --slurpfile errors "$dir/errors.json" \
    --slurpfile policy "$dir/policy.json" \
    --arg summary "$6" --arg repo "$7" --argjson pr "$8" --arg head "$9" --arg base "${10}"
  rm -rf "$dir"
}
