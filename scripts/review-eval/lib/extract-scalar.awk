/uses: *anthropics\/claude-code-action/ { in_action = 1; next }
in_action && $0 ~ ("^ +" key ": +[^|>]") {
  v = $0
  sub("^ +" key ": +", "", v)
  q = substr(v, 1, 1)
  if ((q == "'" || q == "\"") && substr(v, length(v), 1) == q) v = substr(v, 2, length(v) - 2)
  print v
  exit
}
