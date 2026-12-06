def strings_only: type == "array" and all(.[]; type == "string");

def check_user:
  if type != "object" then error("policy must be a JSON object")
  elif (keys - ["max_changed_lines", "t2", "t0", "skip"]) != [] then
    error("unknown policy key: " + ((keys - ["max_changed_lines", "t2", "t0", "skip"]) | join(", ")))
  elif has("max_changed_lines") and ((.max_changed_lines | type) != "number" or .max_changed_lines < 1 or .max_changed_lines != (.max_changed_lines | floor)) then
    error("max_changed_lines must be a positive integer")
  elif (has("t2") and (.t2 | strings_only | not)) or (has("t0") and (.t0 | strings_only | not)) then
    error("t2 and t0 must be arrays of strings")
  elif has("skip") and ((.skip | type) != "object" or (.skip | to_entries | any(.value | strings_only | not))) then
    error("skip must map a reason to an array of strings")
  else . end;

($user | check_user) as $u
| .max_changed_lines = ($u.max_changed_lines // .max_changed_lines)
| .t2 += ($u.t2 // [])
| .t0 += ($u.t0 // [])
| .skip = reduce (($u.skip // {}) | to_entries[]) as $e (.skip; .[$e.key] = ((.[$e.key] // []) + $e.value))
| .policy_version = $version
