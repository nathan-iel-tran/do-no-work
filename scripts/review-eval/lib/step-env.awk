function flush(   i, n, ind, in_env) {
  if (has_action) {
    in_env = 0
    for (i = 1; i <= nbuf; i++) {
      line = buf[i]
      match(line, /^ */)
      ind = RLENGTH
      if (in_env && ind <= env_ind) in_env = 0
      if (in_env) {
        v = line
        sub(/^ +/, "", v)
        k = v
        sub(/:.*/, "", k)
        sub(/^[^:]*: */, "", v)
        gsub(/^['"]|['"]$/, "", v)
        print k "=" v
      }
      if (line ~ ("^ {" (stepind + 2) "}env: *$")) { in_env = 1; env_ind = ind }
    }
  }
  nbuf = 0
  has_action = 0
}
/^ *- (name|uses|id|run|if):/ {
  match($0, /^ */)
  if (stepind == "") stepind = RLENGTH
  if (RLENGTH == stepind) flush()
}
{ buf[++nbuf] = $0 }
/uses: *anthropics\/claude-code-action/ { has_action = 1 }
END { flush() }
