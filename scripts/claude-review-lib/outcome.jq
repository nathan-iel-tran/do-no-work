def quoted: "`" + (tostring | gsub("[\\r\\n\\t]+"; " ") | gsub("`"; "'")) + "`";
def listed: (.[:5] | map(quoted) | join(", ")) + (if length > 5 then " and \(length - 5) more" else "" end);
def blocking: [.findings[] | select(.in_diff and .severity == "important")];
def escalated: [.findings[] | select((.in_diff | not) and (.severity == "important" or (.category == "security" and .severity != "pre_existing")))];
def located: (if .path == "" then "PR body" else "\(.path):\(.start_line)" end);
def exec_log_reason:
  {missing: "the execution log is missing", unparseable: "the execution log could not be parsed", unfinished: "the review did not finish"}[.summary.exec_log];

[(.errors[] | {code: "error", text: .}),
 (select(.tier == "T2") | {code: "t2", text: ("risk tier T2, never auto-approved: " + ([.files[] | select(.tier == "T2") | .path] | listed))}),
 (select(any(.files[]; .review_config)) | {code: "review_config", text: ("the PR changes the review workflow, scripts or policy: " + ([.files[] | select(.review_config) | .path] | listed))}),
 (select(any(.files[]; .human_floor != false)) | {code: "human_floor", text: ("the PR changes files no AI review may approve: " + ([.files[] | select(.human_floor != false) | .path] | listed))}),
 (select(blocking | length > 0) | {code: "important", text: "\(blocking | length) important finding(s) in the diff"}),
 (select(escalated | length > 0) | {code: "outside_diff", text: ("\(escalated | length) important or security finding(s) outside the diff: " + ([escalated[] | located] | listed))}),
 (select(.summary.exec_log != "ok") | {code: "exec_log", text: (exec_log_reason // "the execution log is unusable")}),
 (select(.summary.unseen > 0) | {code: "unseen", text: ("\(.summary.unseen) changed file(s) were not opened: " + ([.files[] | select(.status == "unseen") | .path] | listed))}),
 (select(.summary.lines_changed > .limits.max_changed_lines) | {code: "size", text: "the diff is \(.summary.lines_changed) changed lines, over the cap of \(.limits.max_changed_lines)"})
] as $reasons
| {decision: (if ($reasons | length) == 0 then "REVIEWED" else "needs-human" end), reasons: $reasons}
