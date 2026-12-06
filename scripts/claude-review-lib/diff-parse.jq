def truncation_marker: "\\[[0-9]+ [a-z ]*truncated\\]";

def hunk_counts: if . == null then 1 else tonumber end;

def header_path($line):
  ($line | sub("^diff --git a/"; "")) as $r
  | ((($r | length) - 3) / 2 | floor) as $n
  | ($r[0:$n]) as $p
  | if $n > 0 and $r[$n:$n + 3] == " b/" and $r[$n + 3:] == $p then $p else null end;

def parse_diff($reset_at_truncation):
  split("\n")
  | reduce .[] as $l ({path: null, old: 0, new: 0, oc: 0, nc: 0, entries: {}, headers: []};
      if ($reset_at_truncation and ($l | test(truncation_marker))) then
        .path = null | .oc = 0 | .nc = 0
      elif ($l | startswith("diff --git a/")) then
        header_path($l) as $p
        | .path = $p | .oc = 0 | .nc = 0 | .headers += (if $p == null then [] else [$p] end)
      elif .path != null and ($l | test("^@@ -[0-9]+(,[0-9]+)? \\+[0-9]+(,[0-9]+)? @@")) then
        ($l | capture("^@@ -(?<os>[0-9]+)(,(?<oc>[0-9]+))? \\+(?<ns>[0-9]+)(,(?<nc>[0-9]+))? @@")) as $h
        | .old = ($h.os | tonumber) | .new = ($h.ns | tonumber)
        | .oc = ($h.oc | hunk_counts) | .nc = ($h.nc | hunk_counts)
      elif .oc > 0 or .nc > 0 then
        ($l[0:1]) as $c | ($l[1:]) as $t
        | if $c == "-" and .oc > 0 then .entries[.path] += [["-", .old, $t]] | .old += 1 | .oc -= 1
          elif $c == "+" and .nc > 0 then .entries[.path] += [["+", .new, $t]] | .new += 1 | .nc -= 1
          elif $c == " " and .oc > 0 and .nc > 0 then .old += 1 | .new += 1 | .oc -= 1 | .nc -= 1
          elif $c == "\\" then .
          else .oc = 0 | .nc = 0 end
      else . end)
  | {entries, headers: (.headers | unique)};
