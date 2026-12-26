def strings_only: type == "array" and all(.[]; type == "string");

def land_keys: ["land_allow", "owner_only", "owner_only_branches", "audit_checks", "first_party_owners"];

def bad_land: [land_keys[] as $k | select(has($k) and (.[$k] | strings_only | not)) | $k];

def user_keys: ["max_changed_lines", "t2", "t0", "skip", "human_floor", "second_check"] + land_keys;

def check_user:
  if type != "object" then error("policy must be a JSON object")
  elif (keys - user_keys) != [] then
    error("unknown policy key: " + ((keys - user_keys) | join(", ")))
  elif bad_land != [] then
    error(bad_land | join(", ") + " must be an array of strings")
  elif has("max_changed_lines") and ((.max_changed_lines | type) != "number" or .max_changed_lines < 1 or .max_changed_lines != (.max_changed_lines | floor)) then
    error("max_changed_lines must be a positive integer")
  elif (has("t2") and (.t2 | strings_only | not)) or (has("t0") and (.t0 | strings_only | not)) then
    error("t2 and t0 must be arrays of strings")
  elif has("skip") and ((.skip | type) != "object" or (.skip | to_entries | any(.value | strings_only | not))) then
    error("skip must map a reason to an array of strings")
  elif has("human_floor") and (.human_floor | strings_only | not) then
    error("human_floor must be an array of strings")
  elif has("second_check") and (.second_check | type) != "object" then
    error("second_check must be an object with the key mode")
  elif has("second_check") and ((.second_check | keys) - ["mode"]) != [] then
    error("unknown second_check key: " + (((.second_check | keys) - ["mode"]) | join(", ")))
  elif has("second_check") and (.second_check | has("mode")) and (.second_check.mode | IN("off", "shadow", "enforce") | not) then
    error("second_check mode must be off, shadow or enforce")
  else . end;

($user | check_user) as $u
| .max_changed_lines = ($u.max_changed_lines // .max_changed_lines)
| .t2 += ($u.t2 // [])
| .t0 += ($u.t0 // [])
| .human_floor += ($u.human_floor // [])
| .second_check.mode = ($u.second_check.mode // .second_check.mode)
| .skip = reduce (($u.skip // {}) | to_entries[]) as $e (.skip; .[$e.key] = ((.[$e.key] // []) + $e.value))
| .policy_version = $version
