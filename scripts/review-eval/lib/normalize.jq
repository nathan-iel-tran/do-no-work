def norm_path: gsub("`"; "") | sub("^\\./"; "");

def from_string($i; $verdict):
  . as $s
  | ([$s | capture("^\\s*[`*]*(?<path>[^\\s:`*]+)[`*]*:(?<l1>[0-9]+)(?:[-–](?<l2>[0-9]+))?[`*]*\\s*[-–—:]?\\s*(?<text>.*)$"; "s")] | .[0]) as $m
  | if $m == null then
      {index: $i, path: null, start_line: 0, end_line: 0, category: "unknown", severity: (if $verdict == "BLOCK" then "important" else "nit" end), text: $s, evidence: "", rule_quote: "", located: false}
    else
      ($m.l1 | tonumber) as $a
      | (if $m.l2 == null then $a else ($m.l2 | tonumber) end) as $b
      | {index: $i, path: ($m.path | norm_path), start_line: $a, end_line: $b, category: "unknown",
         severity: (if $verdict == "BLOCK" then "important" else "nit" end), text: $m.text, evidence: "", rule_quote: "",
         located: ($a > 0)}
    end;

def from_object($i):
  {index: $i, path: ((.path // "") | norm_path), start_line: (.start_line // 0), end_line: (.end_line // 0),
   category: (.category // "unknown"), severity: (.severity // "important"),
   text: (.trigger // .description // .text // ""), evidence: (.evidence // ""), rule_quote: (.rule_quote // ""),
   located: ((.path // "") != "" and (.start_line // 0) > 0)};

def valid_shape:
  type == "object" and (.summary | type) == "string" and (.findings | type) == "array"
  and all(.findings[]; type == "string" or type == "object");

def normalize:
  if valid_shape | not then
    {valid: false, verdict: null, decision: null, summary: "", findings: [], blocking: false}
  else
    (.verdict // null) as $v
    | [.findings | to_entries[] | .key as $k | .value | (if type == "string" then from_string($k + 1; $v) else from_object($k + 1) end)] as $f
    | any($f[]; .severity == "important") as $blocking
    | {valid: true, verdict: $v, decision: ($v // (if $blocking then "BLOCK" else "PASS" end)), summary: .summary, findings: $f, blocking: $blocking}
  end;
