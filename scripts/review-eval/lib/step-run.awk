function flush(   i, ind, on, line, text, hit) {
  hit = 0
  for (i = 1; i <= nbuf; i++) if (buf[i] ~ /\.mcp\.json|CLAUDE\.local\.md/) hit = 1
  if (!has_action && hit) {
    on = 0
    for (i = 1; i <= nbuf; i++) {
      line = buf[i]
      match(line, /^ */)
      ind = RLENGTH
      if (on && line !~ /^[ \t]*$/ && ind <= run_ind) on = 0
      if (on) {
        if (bi < 0) bi = ind
        print substr(line, bi + 1)
      } else if (line ~ /^ +run: *[|>][-+]? *$/) {
        on = 1; run_ind = ind; bi = -1
      } else if (line ~ /^ +run: +[^|>]/) {
        text = line
        sub(/^ +run: +/, "", text)
        print text
      }
    }
  }
  nbuf = 0; has_action = 0
}
/^ *- (name|uses|id|run|if):/ {
  match($0, /^ */)
  if (stepind == "") stepind = RLENGTH
  if (RLENGTH == stepind) flush()
}
{ buf[++nbuf] = $0 }
/uses: *anthropics\/claude-code-action/ { has_action = 1 }
END { flush() }
