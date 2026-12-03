#!/bin/bash

report_usage() {
  cat <<'USAGE'
Usage: review-eval report --run-id ID [--format md|json]
Recall by defect: overall, by PR-size bucket (<100, 100-299, 300-999, 1000+ changed lines), by repo, kind and
confidence, with per-run recall, its mean and sample standard deviation, and the share of defects caught in any
and in every run. Run health (ok, no_output, infra), tokens, cost and wall time follow. Needs `score` first.
USAGE
}

report_main() {
  local run_id="" format=md dir
  need_cmds jq
  while [ $# -gt 0 ]; do
    case "$1" in
      -h | --help) report_usage; return 0 ;;
      --run-id) run_id="$2"; shift ;;
      --format) format="$2"; shift ;;
      *) die "unknown option '$1'" 2 ;;
    esac
    shift
  done
  [ -n "$run_id" ] || die "--run-id is required" 2
  case "$format" in md | json) ;; *) die "--format must be md or json" 2 ;; esac
  dir="$RE_HOME/runs/$run_id"
  [ -f "$dir/scores.jsonl" ] || die "no scores for $run_id; run 'review-eval score --run-id $run_id' first" 2
  local json
  json=$(jq -n -L "$RE_DIR/lib" \
    --slurpfile s_in "$dir/scores.jsonl" \
    --slurpfile meta_in "$dir/meta.json" \
    --slurpfile sm_in "$dir/score-meta.json" \
    --slurpfile r_in <(find "$dir" -name 'run-*.json' -exec cat {} +) \
    '$s_in as $scores | $meta_in[0] as $meta | $sm_in[0] as $score_meta | $r_in as $runs | '"$(cat "$RE_DIR/lib/report.jq")")
  if [ "$format" = json ]; then
    jq -S . <<< "$json"
  else
    jq -r -f "$RE_DIR/lib/report-md.jq" <<< "$json"
  fi
}
