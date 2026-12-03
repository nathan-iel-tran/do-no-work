def pct: if . == null then "n/a" else "\(. * 1000 | round / 10)%" end;
def num: if . == null then "n/a" else "\(. * 100 | round / 100)" end;
def spread($m; $s): if $m == null then "n/a" elif $s == null then "\($m | pct) (one run)" else "\($m | pct) +/- \($s * 1000 | round / 10) pts" end;
def row($k; $v): "| \($k) | \($v.covered)/\($v.scorable) | \($v.recall_any | pct) | \($v.recall_important | pct) | \(spread($v.mean_recall_any; $v.sd_recall_any)) | \($v.caught_in_any_run | pct) | \($v.caught_in_every_run | pct) | \($v.unscored) |";
def bucket_order: {"<100": 0, "100-299": 1, "300-999": 2, "1000+": 3};
def table($title; $m):
  ["### \($title)", "", "| group | covered/scorable | recall any | recall important | per-run mean (sd) | caught in any run | caught in every run | unscored |", "|---|---|---|---|---|---|---|---|"]
  + [$m | to_entries | sort_by(bucket_order[.key] // 9, .key)[] | row(.key; .value)];

[ "## Review eval: \(.run_id)",
  "",
  "Reviewer \(.reviewer), model \(.model // "n/a"), \(.runs_per_case) run(s) per case, judge \(.judge_model // "n/a"), range +/-\(.range // "n/a") lines.",
  "Recall is per known defect. `any` = covered by any finding; `important` = covered by an important finding. Per-run recall variance needs more than one run.",
  ""
]
+ table("Overall"; {all: .overall}) + [""]
+ table("By PR size (changed lines)"; .by_bucket) + [""]
+ table("By repo"; .by_repo) + [""]
+ table("By kind"; .by_kind) + [""]
+ table("By confidence"; .by_confidence)
+ ["", "### Per-run recall (any)", "", ((.overall.per_run | map("run \(.run): \(.recall_any | pct) (n=\(.n))")) | join("; "))]
+ ["", "### Run health", "",
   "- runs: \(.health.runs) (ok \(.health.ok), no_output \(.health.no_output), infra \(.health.infra) excluded from recall)",
   "- findings per run: \(.health.findings_per_run | num), unlocated findings: \(.health.unlocated_findings)",
   "- tokens: input \(.health.tokens.input), output \(.health.tokens.output), cache read \(.health.tokens.cache_read), cache creation \(.health.tokens.cache_creation)",
   "- reviewer cost: $\(.health.cost_usd | num), wall: mean \(.health.wall_s_mean | num)s, max \(.health.wall_s_max // "n/a")s, turns mean \(.health.turns_mean | num)",
   "- judge: \(.health.judge_calls) call(s), $\(.health.judge_cost_usd | num) as first called (answers are cached)"]
| .[]
