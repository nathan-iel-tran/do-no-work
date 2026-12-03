def text_of:
  if type == "string" then .
  elif type == "array" then map(if type == "object" then (.text // "") else tostring end) | join("\n")
  else "" end;

def rel: sub("^\\./"; "") | if ($ws != "") and startswith($ws + "/") then .[($ws | length) + 1:] else . end;

def truncation_marker: "\\[[0-9]+ [a-z ]*truncated\\]";

def truncated: test(truncation_marker);

def header_paths:
  split("\n")
  | map(select(startswith("diff --git a/")) | sub("^diff --git a/"; "") | split(" b/") | .[-1]);

def saved_to_file: startswith("<persisted-output>");

def diff_paths:
  if saved_to_file then header_paths[:-1]
  elif truncated then
    [splits(truncation_marker)] as $parts
    | ($parts[0] | header_paths)[:-1] + ($parts[1:] | join("\n") | header_paths)[:-1]
  else header_paths end;

def git_read_command: (.input.command // "") | test("^\\s*git\\s+(diff|log)(\\s|$)");

if type != "array" then error("not an array") else . end
| . as $m
| [$m[] | select(type == "object" and .type == "assistant") | (.message.content // [])[]? | select(type == "object" and .type == "tool_use" and .id != null) | {id, name, input}] as $uses
| ([$m[] | select(type == "object" and .type == "user") | (.message.content // [])[]? | select(type == "object" and .type == "tool_result" and .tool_use_id != null) | {key: .tool_use_id, value: {error: (.is_error // false), text: (.content | text_of)}}] | from_entries) as $results
| [$uses[] | select($results[.id] != null and ($results[.id].error | not))] as $done
| {
    state: (if any($m[]; type == "object" and .type == "result" and .subtype == "success" and ((.is_error // false) | not)) then "ok" else "unfinished" end),
    read: [$done[] | select(.name == "Read") | (.input.file_path // empty) | rel] | unique,
    greps: [$done[] | select(.name == "Grep") | (.input.path // empty) | rel] | unique,
    diffs: [$done[] | select(.name == "Bash" and git_read_command) | $results[.id].text | diff_paths[]] | unique
  }
