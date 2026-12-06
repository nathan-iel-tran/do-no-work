$ranges[0] as $r
| to_entries
| map(.value + {id: "f\(.key + 1)"}
    | . as $f
    | $f + {in_diff: (if $f.category == "proof" then true
                      else any(($r[$f.path] // [])[]; .[0] <= $f.end_line and .[1] >= $f.start_line) end)})
