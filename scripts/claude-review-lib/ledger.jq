$files[0] as $fl
| $exec[0] as $x
| $findings[0] as $fi
| $errors[0] as $er
| $policy[0] as $po
| def opened($f): any($x.read[]; . == $f.path);
  def diffed($f): any($x.diffs[]; . == $f.path);
  def grepped($f): any($x.greps[]; . == $f.path);
  def status($f):
    if $f.skip_reason != null then "skipped"
    elif opened($f) then "read"
    elif diffed($f) then "diff_seen"
    else "unseen" end;
  def tools($f):
    [(if opened($f) then "Read" else empty end),
     (if grepped($f) then "Grep" else empty end),
     (if diffed($f) then "git diff" else empty end)];
  ($fl | map({path, tier, lines_changed, status: status(.), skip_reason, review_config, tools: tools(.)})) as $out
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
