include "normalize";

def rate_limited:
  ((.api_error_status // 0) == 429)
  or ((.result // "") | test("usage limit|rate limit|rate_limit|too many requests|overloaded"; "i"));

($result | if . == null then null else (.structured_output | normalize) end) as $norm
| (if $timed_out then {status: "infra", error: "timeout"}
   elif $result == null then {status: "infra", error: "no_result_event"}
   elif ($result.is_error // false) and ($result | rate_limited) then {status: "infra", error: "rate_limited"}
   elif ($result.subtype // "") == "success" and $norm.valid then {status: "ok", error: null}
   elif (($result.subtype // "") | test("max_turns|max_budget|max_structured")) then {status: "no_output", error: $result.subtype}
   elif ($result.is_error // false) then {status: "infra", error: (($result.subtype // "error") + ": " + (($result.result // "") | .[0:200]))}
   else {status: "no_output", error: "invalid_output"}
   end) as $st
| $st + {
    case: $case, set: $set, run: $run, reviewer: $reviewer, wall_s: $wall, exit_code: $exit,
    turns: ($result.num_turns // null),
    cost_usd: ($result.total_cost_usd // null),
    model: (($result.modelUsage // {}) | keys | .[0] // null),
    subtype: ($result.subtype // null),
    denials: (($result.permission_denials // []) | length),
    tokens: {
      input: ($result.usage.input_tokens // 0),
      output: ($result.usage.output_tokens // 0),
      cache_read: ($result.usage.cache_read_input_tokens // 0),
      cache_creation: ($result.usage.cache_creation_input_tokens // 0)
    },
    stderr_tail: $stderr,
    normalized: ($norm // {valid: false, verdict: null, decision: null, summary: "", findings: [], blocking: false}),
    structured_output: ($result.structured_output // null)
  }
