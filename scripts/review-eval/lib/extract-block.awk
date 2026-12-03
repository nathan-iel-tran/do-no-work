/uses: *anthropics\/claude-code-action/ { in_action = 1; next }
in_action && !cap && $0 ~ ("^ *" key ": *[|>][-+]? *$") {
  match($0, /^ */)
  kind = RLENGTH
  cap = 1
  bi = -1
  next
}
cap {
  if ($0 ~ /^[ \t]*$/) { print ""; next }
  match($0, /^ */)
  ind = RLENGTH
  if (bi < 0) bi = ind
  if (ind <= kind) exit
  print substr($0, bi + 1)
}
