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

def skipped_reasons:
  [.files[] | select(.status == "skipped") | .skip_reason] | unique | map(flat) | join(", ");

def coverage:
  "Tier \(.tier). Coverage: \(.summary.read + .summary.diff_seen)/\(.summary.files_total) files covered, \(.summary.read) read; \(.summary.skipped) skipped"
  + (if .summary.skipped > 0 then ": " + skipped_reasons else "" end)
  + ". Changed lines outside skipped files: \(.summary.lines_changed) of \(.limits.max_changed_lines) allowed.";

def reasons_block:
  if .outcome.decision == "REVIEWED" then []
  else ["", "Not auto-approved, a human decides:"] + [.outcome.reasons[] | "- " + .text] end;

def findings_block:
  [.findings[] | select(.in_diff)] as $in
  | if ($in | length) == 0 then ["", "No findings in the diff."]
    else ["", "Findings in the diff (\($in | length)):"] + bullets($in; 25) end;

def dropped_block:
  [.findings[] | select(.in_diff | not)] as $out
  | if ($out | length) == 0 then []
    else ["", "Outside the diff (\($out | length); important and security findings here need a human):"] + bullets($out; 10) end;

def neutralise_markers: gsub("<!--"; "<! --") | gsub("-->"; "-- >");

([ "## Claude review",
  "",
  "**Outcome: \(.outcome.decision)**",
  "",
  coverage,
  (if .review_summary == "" then empty else "", "Reviewer summary (model output, untrusted):", "", "```text", (.review_summary | redact | gsub("`"; "'") | cap(1500)), "```" end)
]
+ reasons_block
+ findings_block
+ dropped_block
+ ["", "Reviewed commit: `\(.head_sha)`"]
| join("\n") | neutralise_markers)
+ "\n\n<!-- claude-review sha=\(.head_sha) outcome=\(.outcome.decision) -->"
