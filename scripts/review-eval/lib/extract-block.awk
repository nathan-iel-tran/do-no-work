function ind(s) { match(s, /^ */); return RLENGTH }
function clean(v) {
  sub(/[ \t]+#.*$/, "", v)
  sub(/[ \t]+$/, "", v)
  if (v ~ /^".*"$/ || v ~ /^'.*'$/) v = substr(v, 2, length(v) - 2)
  return v
}
function flush(   i, kcol, k, v, line, n, cur, cap, kind, bi, sel, action) {
  if (nbuf == 0 || done) { nbuf = 0; return }
  kcol = stepind + 2
  match(buf[1], /^ *- /)
  buf[1] = substr(buf[1], 1, RLENGTH - 2) "  " substr(buf[1], RLENGTH + 1)
  for (i = 1; i <= nbuf; i++) {
    if (ind(buf[i]) != kcol) continue
    if (buf[i] ~ /^ +id: */) { v = buf[i]; sub(/^ +id: */, "", v); sel = (clean(v) == id) }
    if (buf[i] ~ /^ +uses: *anthropics\/claude-code-action/) action = 1
  }
  if (sel && action) {
    done = 1
    for (i = 1; i <= nbuf; i++) {
      line = buf[i]
      if (cap) {
        if (line ~ /^[ \t]*$/) { print ""; continue }
        n = ind(line)
        if (n <= kind) break
        if (bi < 0) bi = n
        print substr(line, bi + 1)
        continue
      }
      if (line ~ /^[ \t]*(#.*)?$/) continue
      n = ind(line)
      if (n == kcol) { k = line; sub(/^ +/, "", k); sub(/:.*/, "", k); cur = k }
      if (cur == "with" && n == kcol + 2 && line ~ ("^ +" key ": *[|>][-+]? *$")) { cap = 1; kind = n; bi = -1 }
    }
  }
  nbuf = 0
}
{
  blank = ($0 ~ /^[ \t]*(#.*)?$/)
  n = ind($0)
  if (in_steps && !blank) {
    if (n < stepind || (n == stepind && $0 !~ /^ *- /)) { flush(); in_steps = 0 }
    else if (n == stepind) flush()
  }
  if (!in_steps && !blank) {
    if (awaiting && $0 ~ /^ *- /) { stepind = n; in_steps = 1 }
    awaiting = ($0 ~ /^ *steps: *$/)
  }
  if (in_steps) buf[++nbuf] = $0
}
END { flush() }
