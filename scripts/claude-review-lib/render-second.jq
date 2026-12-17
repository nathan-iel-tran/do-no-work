include "redact";

def flat: tostring | gsub("[\\r\\n\\t]+"; " ") | gsub("`"; "'");
def cap($n): if length > $n then .[:$n] + "..." else . end;
def code($n): "`" + (flat | cap($n)) + "`";
def code: code(300);
def where:
  if .path == "" then "PR body"
  elif .start_line == .end_line then "\(.path):\(.start_line)"
  else "\(.path):\(.start_line)-\(.end_line)" end;

def finding_line:
  redact_finding
  | "- \(.severity) \(.category) " + (where | code) + " " + (.trigger | code)
  + (if .rule_quote != "" then " Rule: " + (.rule_quote | code) else "" end)
  + (if .evidence != "" then " Evidence: " + (.evidence | code) else "" end);

def bullets($xs; $max):
  ($xs[:$max] | map(finding_line))
  + (if ($xs | length) > $max then ["- and \(($xs | length) - $max) more in the ledger artifact"] else [] end);

def shadow: .second_check.mode == "shadow";
def decision: .outcome.decision;
def covered: [.second_check.targets[] | select(.status == "read" or .status == "diff_seen")] | length;

def verdict_line:
  if shadow then "**Would decide: \(decision)**" else "**Outcome: \(decision)**" end;

def scope_line:
  "Second check (`\(.second_check.model)`, fresh context): read \(covered)/\(.second_check.targets | length) target file(s) in \(.second_check.chunks) chunk(s) across \(.second_check.batches) batch(es)";

def target_line:
  "- " + (.path | code) + " (" + (.reasons | join(", ") | flat) + "): " + (.status | flat);

def targets_block:
  .second_check.targets as $t
  | ["", "Targets:"] + ($t[:25] | map(target_line))
  + (if ($t | length) > 25 then ["- and \(($t | length) - 25) more in the ledger artifact"] else [] end);

def reasons_block:
  if decision == "REVIEWED" then []
  else ["", (if shadow then "A human would decide:" else "Not auto-approved, a human decides:" end)] + [.outcome.reasons[] | "- " + .text] end;

def findings_block:
  [.findings[] | select(.in_diff)] as $in
  | if ($in | length) == 0 then ["", "No findings in the diff."]
    else ["", "Findings in the diff (\($in | length)):"] + bullets($in; 25) end;

def dropped_block:
  [.findings[] | select(.in_diff | not)] as $out
  | if ($out | length) == 0 then []
    else ["", "Outside the diff (\($out | length); important and security findings here need a human):"] + bullets($out; 10) end;

def dm_block:
  if shadow and .second_check.dm == "failed" then ["", "The would-approve DM could not be sent."] else [] end;

def approval_block:
  if decision == "REVIEWED" and (shadow | not) then ["", "reviewed-by: second-check (\(.second_check.model))"] else [] end;

def neutralise_markers: gsub("<!--"; "<! --") | gsub("-->"; "-- >");

def comment:
  ([ "## Claude review: second check" + (if shadow then " (shadow)" else "" end),
     "",
     verdict_line,
     "",
     scope_line,
     "First pass vouched for \(.second_check.vouched | length) other file(s)."
   ]
   + targets_block
   + reasons_block
   + findings_block
   + dropped_block
   + dm_block
   + approval_block
   + ["", "Reviewed commit: `\(.head_sha)`"]
   | join("\n") | neutralise_markers)
  + "\n\n<!-- claude-review-second sha=\(.head_sha) mode=\(.second_check.mode) outcome=\(decision) reviewed-by=second-check -->";

def cell: flat | gsub("\\|"; "/");

def summary_md:
  (["### Claude review: second check (\(.second_check.mode))",
    "",
    "\(decision) on `\(.head_sha)` with `\(.second_check.model)`: \(covered)/\(.second_check.targets | length) target file(s), \(.second_check.chunks) chunk(s), \(.second_check.batches) batch(es).",
    "",
    "| Target | Reasons | Status | Chunks |",
    "|---|---|---|---|"]
   + [.second_check.targets[] | "| `\(.path | cell)` | \(.reasons | join(", ") | cell) | \(.status | cell) | \(.chunk_ids | join(", ") | cell) |"]
   | join("\n"));

def pending:
  (["## Claude review: second check", "", "**Second check: deciding**", "",
    "A second review of this pull request is running. This comment is replaced with the result.", "",
    "Reviewed commit: `\(.head_sha)`"] | join("\n"))
  + "\n\n<!-- claude-review-second sha=\(.head_sha) mode=\(.second_check.mode) outcome=pending -->";

if $view == "summary" then summary_md elif $view == "pending" then pending else comment end
