def quoted: "`" + (tostring | gsub("[\\r\\n\\t]+"; " ") | gsub("`"; "'")) + "`";
def listed: (.[:5] | map(quoted) | join(", ")) + (if length > 5 then " and \(length - 5) more" else "" end);
def blocking: [.findings[] | select(.in_diff and .severity == "important")];
def escalated: [.findings[] | select((.in_diff | not) and (.severity == "important" or (.category == "security" and .severity != "pre_existing")))];
def located: (if .path == "" then "PR body" else "\(.path):\(.start_line)" end);
def exec_log_reason:
  {missing: "a batch execution log is missing", unparseable: "a batch execution log could not be parsed", unfinished: "a batch did not finish"}[.summary.exec_log];
def floor_paths: .second_check.floor_paths;

[(.errors[] | {code: "error", text: .}),
 (select((floor_paths | type) != "array" or (floor_paths | length) > 0)
  | {code: "human_floor", text: ("the PR changes files no AI review may approve: " + ((floor_paths | if type == "array" then listed else "unknown" end)))}),
 (select(blocking | length > 0) | {code: "important", text: "\(blocking | length) important finding(s) in the diff"}),
 (select(escalated | length > 0) | {code: "outside_diff", text: ("\(escalated | length) important or security finding(s) outside the diff: " + ([escalated[] | located] | listed))}),
 (select(.summary.exec_log != "ok") | {code: "exec_log", text: (exec_log_reason // "a batch execution log is unusable")}),
 (select(.summary.unseen > 0) | {code: "unseen", text: ("\(.summary.unseen) target file(s) were not fully shown: " + ([.files[] | select(.status == "unseen") | .path] | listed))}),
 (select(.second_check.mode == "enforce" and .second_check.audit_ready != true)
  | {code: "audit_unavailable", text: "enforce needs both DISCORD_BOT_TOKEN and DISCORD_OWNER_ID for the approval DM"})
] as $reasons
| {decision: (if ($reasons | length) == 0 then "REVIEWED" else "needs-human" end), reasons: $reasons}
