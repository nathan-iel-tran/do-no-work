def quoted: "`" + (tostring | gsub("[\\r\\n\\t]+"; " ") | gsub("`"; "'")) + "`";
def listed: (.[:5] | map(quoted) | join(", ")) + (if length > 5 then " and \(length - 5) more" else "" end);

def silent: {mode: "skip", reasons: [], plan: null};
def skip($reasons): {mode: "skip", reasons: $reasons, plan: null};
def why($code; $text): {code: $code, text: $text};

def count_ok: type == "number" and . >= 1 and . == floor;
def turns_ok: type == "number" and . >= 0 and . == floor;
def plain_text: type == "string" and length > 0 and (test("[^A-Za-z0-9._-]") | not);
def commit_id: type == "string" and length == 40 and (test("[^0-9a-f]") | not);

def fixed_file($path): 4 * ($path | utf8bytelength) + 200;
def fixed_slice: 128;
def line_cost($e): ($e[2] | utf8bytelength) + 2;

def check_config($sc):
  if ($sc.model | plain_text | not) then error("second_check.model is not a plain model id") else . end
  | if ($sc.resolvable | type) != "array" or ($sc.resolvable | all(.[]; type == "string") | not) then
      error("second_check.resolvable is not an array of strings") else . end
  | if ([$sc.chunk_lines, $sc.chunk_bytes, $sc.batch_chunks, $sc.max_batches] | all(count_ok) | not) then
      error("second_check chunk_lines, chunk_bytes, batch_chunks and max_batches must be positive integers") else . end
  | if ([$sc.turns_per_chunk, $sc.base_turns] | all(turns_ok) | not) then
      error("second_check turns_per_chunk and base_turns must be non-negative integers") else . end;

def check_inputs($l; $fl; $ch):
  if ($l | type) != "object" or ($l.files | type) != "array" or ($fl | type) != "array" or ($ch | type) != "object" then
    error("the ledger, classified files and diff map must be an object, an array and an object")
  elif ($l.outcome.decision | IN("REVIEWED", "needs-human") | not) or ($l.outcome.reasons | type) != "array"
      or ($l.outcome.reasons | all(.[]; (.code | type) == "string") | not) then
    error("the ledger has no usable first-pass outcome")
  elif ($l.head_sha | commit_id | not) or ($l.pr | type) != "number"
      or ($l.repo | type) != "string" or ($l.base_rev | type) != "string" then
    error("the ledger has no repo, PR number, base revision or full head commit id")
  elif ([$l.files[], $fl[]] | all(.[]; type == "object" and (.path | type) == "string" and (.path | length) > 0) | not) then
    error("a file entry has no path")
  elif ([$l.files[].path] | length) != ([$l.files[].path] | unique | length)
      or ([$fl[].path] | length) != ([$fl[].path] | unique | length)
      or ([$l.files[].path] | sort) != ([$fl[].path] | sort) then
    error("the ledger and the classified files do not list the same paths")
  else . end;

def continues($cur; $d; $e):
  if $cur == null then false
  elif $e[0] == "-" then ($cur.adds | length) == 0 and $e[1] == ($cur.dels[-1][1] + 1)
  elif ($cur.adds | length) > 0 then $e[1] == ($cur.adds[-1][1] + 1)
  else $e[1] == ($cur.dels[0][1] + $d) end;

def finish($h; $d):
  ($h.dels | length) as $c
  | ($h.adds | length) as $a
  | (if $a > 0 then $h.adds[0][1] else $h.dels[0][1] + $d end) as $n
  | (if $c > 0 then $h.dels[0][1] else $n - $d end) as $o
  | $h + {c: $c, a: $a, n: $n, o: $o};

def hunks:
  reduce .[] as $e ({done: [], cur: null, d: 0};
    if continues(.cur; .d; $e) then
      .cur |= (if $e[0] == "-" then .dels += [$e] else .adds += [$e] end)
    else
      (if .cur != null then (finish(.cur; .d) as $h | .done += [$h] | .d += ($h.a - $h.c)) else . end)
      | .cur = (if $e[0] == "-" then {dels: [$e], adds: []} else {dels: [], adds: [$e]} end)
    end)
  | if .cur != null then .done + [finish(.cur; .d)] else .done end;

def slice_of($h; $items):
  ([$items[] | select(.[0] == "-")]) as $d
  | ([$items[] | select(.[0] == "+")]) as $a
  | {old: [(if ($d | length) > 0 then $d[0][1] else $h.o + $h.c - 1 end), ($d | length)],
     new: [(if ($a | length) > 0 then $a[0][1] else $h.n - 1 end), ($a | length)]}
  | if .old[0] < 0 or .new[0] < 0 then error("inconsistent hunk numbering") else . end;

def pieces($base; $max_lines; $max_bytes):
  reduce .[] as $e ({done: [], cur: [], bytes: ($base + fixed_slice)};
    line_cost($e) as $lc
    | if (.cur | length) > 0 and ((.cur | length) + 1 > $max_lines or .bytes + $lc > $max_bytes) then
        .done += [.cur] | .cur = [$e] | .bytes = ($base + fixed_slice + $lc)
      else .cur += [$e] | .bytes += $lc end)
  | .done + [.cur];

def open_chunk($base): {slices: [], lines: 0, bytes: $base};

def put($h; $items):
  .cur.slices += [slice_of($h; $items)]
  | .cur.lines += ($items | length)
  | .cur.bytes += (fixed_slice + ($items | map(line_cost(.)) | add));

def roll($base):
  if .cur.lines > 0 then .done += [.cur] | .cur = open_chunk($base) else . end;

def chunks_of($path; $max_lines; $max_bytes):
  fixed_file($path) as $base
  | hunks as $hs
  | if ($hs | length) == 0 then [{path: $path, slices: [], lines: 0}]
    else
      (reduce $hs[] as $h ({done: [], cur: open_chunk($base)};
         ($h.dels + $h.adds) as $items
         | (fixed_slice + ($items | map(line_cost(.)) | add)) as $cost
         | if .cur.lines + ($items | length) <= $max_lines and .cur.bytes + $cost <= $max_bytes then
             put($h; $items)
           elif ($items | length) <= $max_lines and $base + $cost <= $max_bytes then
             roll($base) | put($h; $items)
           else
             roll($base)
             | reduce ($items | pieces($base; $max_lines; $max_bytes) | to_entries[]) as $p (.;
                 (if $p.key > 0 then roll($base) else . end) | put($h; $p.value))
           end)
       | .done + (if .cur.lines > 0 then [.cur] else [] end))
      | map({path: $path, slices, lines})
    end;

def chunkable($path; $entries; $max_bytes):
  all($entries[]; fixed_file($path) + fixed_slice + line_cost(.) <= $max_bytes);

$policy[0] as $po
| $ledger[0] as $l
| $files[0] as $fl
| $changes[0] as $ch
| ($po.second_check // error("the policy has no second_check")) as $sc
| ($sc.mode | if IN("off", "shadow", "enforce") then . else error("second_check.mode is not off, shadow or enforce") end) as $mode
| if $mode == "off" or $workflow != "1" then silent
  else
    ($l | check_inputs($l; $fl; $ch)) as $inputs_ok
    | if $l.outcome.decision == "REVIEWED" then silent
      else
        ($sc | check_config($sc)) as $config_ok
        | (reduce $l.outcome.reasons[].code as $c ([]; if any(.[]; . == $c) then . else . + [$c] end)) as $codes
        | if ($codes | length) == 0 then error("needs-human with no reason") else . end
        | [("t2", "unseen", "size") | select(IN($sc.resolvable[]))] as $effective
        | [$codes[] | select(IN($effective[]) | not)] as $unresolvable
        | ([$l.files[], $fl[]] | map(select(.human_floor != false) | .path) | unique) as $floor
        | ($first_model == "" or $first_model == $sc.model) as $same_model
        | [
            (if ($unresolvable | length) > 0 then why("not_resolvable"; "not resolvable: " + ($unresolvable | listed)) else empty end),
            (if ($floor | length) > 0 then why("human_floor"; "human floor: " + ($floor | listed)) else empty end),
            (if $same_model then why("same_model"; "same_model: the first-pass model is unset or equals the second-check model") else empty end)
          ] as $static
        | if ($static | length) > 0 then skip($static)
          else
            ($fl | map({key: .path, value: .}) | from_entries) as $cls
            | [$l.files[] | . as $f
               | [(if any($codes[]; . == "t2") and $f.tier == "T2" then "t2" else empty end),
                  (if any($codes[]; . == "unseen") and $f.status == "unseen" then "unseen" else empty end),
                  (if any($codes[]; . == "size") and $f.status != "skipped" then "size" else empty end)] as $r
               | select(($r | length) > 0)
               | {path: $f.path, reasons: $r, lines: (($ch[$f.path] // []) | length), expected: $f.lines_changed}]
              | sort_by(.path) as $targets
            | if ($targets | length) == 0 then error("the first-pass reasons name no target file")
              elif any($targets[]; .lines != .expected) then error("a target's changed lines are not all in the diff map")
              else . end
            | [$targets[] | select(
                ($cls[.path] | .binary != false or .mode_old == "160000" or .mode_new == "160000") or (.path | startswith("\""))
              ) | .path] as $unreviewable
            | if ($unreviewable | length) > 0 then skip([why("unreviewable"; "unreviewable: " + ($unreviewable | listed))])
              else
                [$targets[] | select(chunkable(.path; ($ch[.path] // []); $sc.chunk_bytes) | not) | .path] as $unchunkable
                | if ($unchunkable | length) > 0 then skip([why("unchunkable"; "unchunkable: " + ($unchunkable | listed))])
                  elif ($targets | map(.lines) | add) > $sc.chunk_lines * $sc.batch_chunks * $sc.max_batches then
                    skip([why("too_large"; "too_large: the targets cannot fit in \($sc.max_batches) batch(es)")])
                  else
                    [$targets[] | . as $t | ($ch[$t.path] // []) | chunks_of($t.path; $sc.chunk_lines; $sc.chunk_bytes)[]]
                    | to_entries
                    | map({id: "c\(.key + 1)"} + .value) as $chunks
                    | [range(0; $chunks | length; $sc.batch_chunks) as $i | $chunks[$i:$i + $sc.batch_chunks]]
                    | to_entries
                    | map({id: "b\(.key + 1)", chunks: (.value | map(.id)), max_turns: ($sc.base_turns + $sc.turns_per_chunk * (.value | length))}) as $batches
                    | if ($batches | length) > $sc.max_batches then
                        skip([why("too_large"; "too_large: the targets need \($batches | length) batches, over the limit of \($sc.max_batches)")])
                      else
                        (if $mode == "enforce" and $eval_ok == "true" then "enforce" else "shadow" end) as $final
                        | (if $mode == "enforce" and $final == "shadow"
                           then [why("enforce_unverified"; "enforce requested, but the second-check configuration at tools-ref has no passing adversarial record")]
                           else [] end) as $reasons
                        | ([$targets[].path]) as $tpaths
                        | {
                            mode: $final,
                            reasons: $reasons,
                            plan: {
                              schema: 1,
                              repo: $l.repo,
                              pr: $l.pr,
                              head_sha: $l.head_sha,
                              base_rev: $l.base_rev,
                              mode: $final,
                              model: $sc.model,
                              first_model: $first_model,
                              policy_version: $po.policy_version,
                              first_pass: {
                                reasons: $codes,
                                vouched: ([$l.files[] | select((.path | IN($tpaths[]) | not) and (.status == "diff_seen" or .status == "read")) | .path] | sort)
                              },
                              targets: ($targets | map({path, reasons, lines})),
                              chunks: $chunks,
                              batches: $batches,
                              limits: {chunk_lines: $sc.chunk_lines, chunk_bytes: $sc.chunk_bytes, batch_chunks: $sc.batch_chunks, max_batches: $sc.max_batches},
                              config_digest: (if $digest == "" then null else $digest end),
                              reasons: ($reasons | map(.code))
                            }
                          }
                      end
                  end
              end
          end
      end
  end
