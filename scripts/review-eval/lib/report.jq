def mean: if length == 0 then null else add / length end;
def sd: if length < 2 then null else (mean as $m | map((. - $m) | . * .) | add / (length - 1) | sqrt) end;
def r3: if . == null then null else (. * 1000 | round) / 1000 end;
def frac($n; $d): if $d == 0 then null else $n / $d end;
def bucket: if . < 100 then "<100" elif . < 300 then "100-299" elif . < 1000 then "300-999" else "1000+" end;
def pct: if . == null then "n/a" else "\(. * 1000 | round / 10)%" end;
def num: if . == null then "n/a" else "\(. * 100 | round / 100)" end;

def stats($rows):
  ($rows | map(select(.unscored | not))) as $sc
  | ($sc | map(.run) | unique) as $runs
  | ($sc | group_by([.case, .defect])) as $defects
  | {
      defects: ($defects | length),
      scorable: ($sc | length),
      covered: ($sc | map(select(.covered)) | length),
      covered_important: ($sc | map(select(.covered_important)) | length),
      unscored: (($rows | length) - ($sc | length)),
      recall_any: (frac(($sc | map(select(.covered)) | length); ($sc | length)) | r3),
      recall_important: (frac(($sc | map(select(.covered_important)) | length); ($sc | length)) | r3),
      per_run: [$runs[] as $k | ($sc | map(select(.run == $k))) as $r
        | {run: $k, n: ($r | length),
           recall_any: (frac(($r | map(select(.covered)) | length); ($r | length)) | r3),
           recall_important: (frac(($r | map(select(.covered_important)) | length); ($r | length)) | r3)}],
      caught_in_any_run: (frac(($defects | map(select(any(.[]; .covered))) | length); ($defects | length)) | r3),
      caught_in_every_run: (frac(($defects | map(select(all(.[]; .covered))) | length); ($defects | length)) | r3)
    }
  | . + {
      mean_recall_any: ([.per_run[].recall_any | select(. != null)] | mean | r3),
      sd_recall_any: ([.per_run[].recall_any | select(. != null)] | sd | r3),
      mean_recall_important: ([.per_run[].recall_important | select(. != null)] | mean | r3),
      sd_recall_important: ([.per_run[].recall_important | select(. != null)] | sd | r3)
    };

def groups($rows; f):
  $rows | group_by(f) | map({key: (.[0] | f), value: stats(.)}) | from_entries;

def health($runs):
  {
    runs: ($runs | length),
    ok: ($runs | map(select(.status == "ok")) | length),
    no_output: ($runs | map(select(.status == "no_output")) | length),
    infra: ($runs | map(select(.status == "infra")) | length),
    infra_errors: ($runs | map(select(.status == "infra") | .error) | group_by(.) | map({key: .[0], value: length}) | from_entries),
    findings_per_run: ($runs | map(.normalized.findings | length) | mean | r3),
    unlocated_findings: ($runs | map([.normalized.findings[] | select(.located | not)] | length) | add // 0),
    tokens: {
      input: ($runs | map(.tokens.input) | add // 0), output: ($runs | map(.tokens.output) | add // 0),
      cache_read: ($runs | map(.tokens.cache_read) | add // 0), cache_creation: ($runs | map(.tokens.cache_creation) | add // 0)
    },
    cost_usd: ($runs | map(.cost_usd // 0) | add // 0 | r3),
    wall_s_mean: ($runs | map(.wall_s) | mean | r3),
    wall_s_max: ($runs | map(.wall_s) | max),
    turns_mean: ($runs | map(.turns // empty) | mean | r3)
  };

($scores | map(. + {bucket: (.changed | bucket)})) as $rows
| {
    run_id: $meta.run_id, reviewer: $meta.reviewer, model: $meta.model, runs_per_case: $meta.runs,
    judge_model: ($score_meta.judge_model // null), range: ($score_meta.range // null),
    overall: stats($rows),
    by_bucket: groups($rows; .bucket),
    by_repo: groups($rows; .repo),
    by_kind: groups($rows; .kind),
    by_confidence: groups($rows; .confidence),
    health: health($runs) + {judge_cost_usd: ($rows | map(.judge_cost_usd // 0) | add // 0 | r3), judge_calls: ($rows | map(select(.candidates | length > 0)) | length)}
  }
