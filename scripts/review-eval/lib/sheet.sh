#!/bin/bash

sheet_usage() {
  cat <<'USAGE'
Usage: review-eval sheet --run-id ID
Writes sheet.csv and sheet.md in the run directory: every important finding of a precision-set run, with the PR link,
location, text and evidence, and empty label and notes columns to fill by hand (tp, fp or unsure). Precision is not computed.
USAGE
}

sheet_main() {
  local run_id="" dir n
  need_cmds jq
  while [ $# -gt 0 ]; do
    case "$1" in
      -h | --help) sheet_usage; return 0 ;;
      --run-id) run_id="$2"; shift ;;
      *) die "unknown option '$1'" 2 ;;
    esac
    shift
  done
  [ -n "$run_id" ] || die "--run-id is required" 2
  dir="$RE_HOME/runs/$run_id"
  [ -d "$dir" ] || die "no such run: $dir" 2
  [ "$(jq -r .set "$dir/meta.json")" = precision ] || die "run $run_id is not a precision run" 2
  local rows
  rows=$(find "$dir" -name 'run-*.json' -exec cat {} + | jq -s -c '
    def one: gsub("[\\r\\n\\t]+"; " ");
    [.[] | select(.status != "infra") | . as $r | $r.normalized.findings[] | select(.severity == "important")
      | {case: $r.case, run: $r.run, finding: .index, severity, category, path: (.path // ""), start_line, end_line,
         text: (.text | one | .[0:500]), evidence: (.evidence | one | .[0:400])}]
    | sort_by(.case, .run, .finding)')
  local urls
  urls=$(find "$RE_HOME/dataset/precision" -name '*.json' -exec cat {} + | jq -s -c 'map({(.id): .url}) | add // {}')
  jq -r --argjson urls "$urls" '
    ["case", "url", "run", "finding", "severity", "category", "path", "start_line", "end_line", "text", "evidence", "label", "notes"],
    (.[] | [.case, ($urls[.case] // ""), .run, .finding, .severity, .category, .path, .start_line, .end_line, .text, .evidence, "", ""])
    | @csv' <<< "$rows" | atomic_write "$dir/sheet.csv"
  jq -r --argjson urls "$urls" '
    def cell: gsub("\\|"; "\\|");
    "| case | run | # | category | location | text | label |", "|---|---|---|---|---|---|---|",
    (.[] | "| [\(.case)](\($urls[.case] // "")) | \(.run) | \(.finding) | \(.category) | `\(.path):\(.start_line)-\(.end_line)` | \(.text | cell) | |")' <<< "$rows" | atomic_write "$dir/sheet.md"
  n=$(jq 'length' <<< "$rows")
  log "sheet: $n important finding(s) on $(jq 'map(.case) | unique | length' <<< "$rows") PR(s); label them in $dir/sheet.csv"
}
