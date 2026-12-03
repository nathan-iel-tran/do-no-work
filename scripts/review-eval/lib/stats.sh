#!/bin/bash

stats_usage() {
  cat <<'USAGE'
Usage: review-eval stats
Prints the dataset counts per repo (merged PRs, fix and revert PRs, recall cases and defects by kind and confidence,
precision pool, skip reasons) and the size of the recall and precision sets.
USAGE
}

stats_main() {
  need_cmds jq
  case "${1:-}" in -h | --help) stats_usage; return 0 ;; esac
  local dir="$RE_HOME/dataset"
  [ -d "$dir/manifest" ] || die "no dataset in $dir; run 'review-eval mine' first" 1
  local precision=0
  [ -d "$dir/precision" ] && precision=$(find "$dir/precision" -name '*.json' | wc -l | tr -d ' ')
  find "$dir/manifest" -name '*.json' -exec cat {} + | jq -s -r --argjson precision "$precision" '
    sort_by(.repo) as $m
    | ($m[] | "\(.repo): merged \(.merged_prs), fix PRs \(.fix_prs), reverts \(.revert_prs), recall cases \(.recall_cases), defects \(.recall_defects) \(.by_kind), confidence \(.by_confidence), pool \(.precision_pool), skips \(.skips)"),
      "TOTAL: repos \($m | length), merged \([$m[].merged_prs] | add), recall cases \([$m[].recall_cases] | add), recall defects \([$m[].recall_defects] | add), precision pool \([$m[].precision_pool] | add), precision set \($precision)",
      "TOTAL by kind: \([$m[].by_kind | to_entries[]] | group_by(.key) | map({key: .[0].key, value: ([.[].value] | add)}) | from_entries)",
      "TOTAL by confidence: \([$m[].by_confidence | to_entries[]] | group_by(.key) | map({key: .[0].key, value: ([.[].value] | add)}) | from_entries)"'
}
