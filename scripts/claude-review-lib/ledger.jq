$files[0] as $fl
| $exec[0] as $x
| $changes[0] as $ch
| $findings[0] as $fi
| $errors[0] as $er
| $policy[0] as $po
| def key: "\(.[0])\(.[1])\t\(.[2])";
  def real($f): $ch[$f.path] // [];
  def shown_keys($f): (($x.shown[$f.path] // []) | map({(key): true}) | add // {});
  def missing($f): (shown_keys($f)) as $k | [real($f)[] | select($k[key] | not)];
  def reads_of($f): [$x.reads[] | select(.path == $f.path)];
  def in_reads($f; $n): any(reads_of($f)[]; .start <= $n and $n <= .end);
  def readable($e): ($e[2] | length) <= 2000;
  def header_seen($f): any($x.headers[]; . == $f.path);
  def diff_covered($f):
    if (real($f) | length) == 0 then header_seen($f) else (missing($f) | length) == 0 end;
  def read_covered($f):
    if (real($f) | length) == 0 then (reads_of($f) | length) > 0
    else all(missing($f)[]; .[0] == "+" and readable(.) and in_reads($f; .[1])) end;
  def grepped($f): any($x.greps[]; . == $f.path);
  def status($f):
    if $f.skip_reason != null then "skipped"
    elif diff_covered($f) then "diff_seen"
    elif read_covered($f) then "read"
    else "unseen" end;
  def tools($f):
    [(if (reads_of($f) | length) > 0 then "Read" else empty end),
     (if grepped($f) then "Grep" else empty end),
     (if header_seen($f) or ((shown_keys($f) | length) > 0) then "git diff" else empty end)];
  ($fl | map({path, tier, lines_changed, status: status(.), skip_reason, review_config, human_floor, tools: tools(.)})) as $out
| ($out | map(select(.status == "unseen")) | length) as $unseen
| {
    schema: 1,
    repo: $repo,
    pr: $pr,
    head_sha: $head,
    base_rev: $base,
    author_kind: null,
    policy_version: $po.policy_version,
    pipeline_version: "phase1",
    tier: ((($out | map(.tier | ltrimstr("T") | tonumber) | max) // 0) | "T\(.)"),
    review_summary: $summary,
    limits: {max_changed_lines: $po.max_changed_lines},
    errors: $er,
    files: $out,
    findings: ($fi | map(. + {found_by: null, verifier_model: null, verification: null, outcome: null})),
    summary: {
      files_total: ($out | length),
      read: ($out | map(select(.status == "read")) | length),
      diff_seen: ($out | map(select(.status == "diff_seen")) | length),
      skipped: ($out | map(select(.status == "skipped")) | length),
      unseen: $unseen,
      lines_changed: ($out | map(select(.status != "skipped") | .lines_changed) | add // 0),
      dropped_findings: ($fi | map(select(.in_diff | not)) | length),
      exec_log: $x.state,
      complete: ($x.state == "ok" and $unseen == 0 and ($er | length) == 0)
    }
  }
