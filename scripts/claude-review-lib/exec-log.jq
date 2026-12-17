include "diff-parse";

def text_of:
  if type == "string" then .
  elif type == "array" then map(if type == "object" then (.text // "") else tostring end) | join("\n")
  else "" end;

def rel: sub("^\\./"; "") | if ($ws != "") and startswith($ws + "/") then .[($ws | length) + 1:] else . end;

def show_command:
  (.input.command // "") as $c
  | ($c | test("^\\s*(\\./)?\\.claude-review-tools/scripts/claude-review-show\\.sh\\s+(diff|log|chunk)(\\s|$)")) and (($c | test("[|;&<>`$()\\n]")) | not);

def read_window:
  ((.input.offset // 1) | if type == "number" and . >= 1 then . else 1 end) as $s
  | ((.input.limit // 2000) | if type == "number" and . >= 1 then (if . > 2000 then 2000 else . end) else 0 end) as $n
  | {start: $s, end: ($s + $n - 1)};

def merge_entries: reduce .[] as $e ({}; reduce ($e | to_entries[]) as $kv (.; .[$kv.key] = ((.[$kv.key] // []) + $kv.value)));

if type != "array" then error("not an array") else . end
| . as $m
| [$m[] | select(type == "object" and .type == "assistant") | (.message.content // [])[]? | select(type == "object" and .type == "tool_use" and .id != null) | {id, name, input}] as $uses
| ([$m[] | select(type == "object" and .type == "user") | (.message.content // [])[]? | select(type == "object" and .type == "tool_result" and .tool_use_id != null) | {key: .tool_use_id, value: {error: (.is_error // false), text: (.content | text_of)}}] | from_entries) as $results
| [$uses[] | select($results[.id] != null and ($results[.id].error | not))] as $done
| [$done[] | select(.name == "Bash" and show_command) | $results[.id].text | parse_diff(true)] as $parsed
| {
    state: (if any($m[]; type == "object" and .type == "result" and .subtype == "success" and ((.is_error // false) | not)) then "ok" else "unfinished" end),
    reads: [$done[] | select(.name == "Read" and ((.input.file_path // "") != "")) | ({path: (.input.file_path | rel)} + read_window)],
    greps: [$done[] | select(.name == "Grep") | (.input.path // empty) | rel] | unique,
    shown: ([$parsed[] | .entries] | merge_entries | map_values(unique)),
    headers: ([$parsed[] | .headers[]] | unique)
  }
