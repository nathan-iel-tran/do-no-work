def is_count: type == "number" and . == floor and . >= 0;
def blank: type != "string" or (gsub("\\s"; "") == "");
def categories: ["logic", "security", "rule", "crash", "proof"];
def severities: ["important", "nit", "pre_existing"];

def finding_errors($n):
  . as $f
  | if ($f | type) != "object" then ["finding \($n): not an object"]
    else
      [(("path", "trigger", "rule_quote", "evidence") as $k | select(($f[$k] | type) != "string") | "finding \($n): \($k) must be a string"),
       (("start_line", "end_line") as $k | select(($f[$k] | is_count) | not) | "finding \($n): \($k) must be a non-negative integer"),
       (select(any(categories[]; . == $f.category) | not) | "finding \($n): unknown category"),
       (select(any(severities[]; . == $f.severity) | not) | "finding \($n): unknown severity"),
       (select($f.category == "rule" and ($f.rule_quote | blank)) | "finding \($n): rule finding has no rule_quote"),
       (select($f.severity == "important" and ($f.trigger | blank)) | "finding \($n): important finding has no trigger"),
       (select(($f.start_line | is_count) and ($f.end_line | is_count) and $f.end_line < $f.start_line) | "finding \($n): end_line is before start_line")]
    end;

if type != "object" then ["review output is not a JSON object"]
elif (.summary | type) != "string" then ["review output has no summary string"]
elif (.findings | type) != "array" then ["review output has no findings array"]
else [.findings | to_entries[] | . as $e | $e.value | finding_errors($e.key + 1)] | flatten | .[:5]
end
| .[]
