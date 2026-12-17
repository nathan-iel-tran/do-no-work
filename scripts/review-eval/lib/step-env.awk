function ind(s) { match(s, /^ */); return RLENGTH }
function clean(v) {
  sub(/[ \t]+#.*$/, "", v)
  sub(/[ \t]+$/, "", v)
  if (v ~ /^".*"$/ || v ~ /^'.*'$/) v = substr(v, 2, length(v) - 2)
  return v
}
function flush(   i, kcol, k, v, line, n, in_env, sel, action) {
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
    in_env = 0
    for (i = 1; i <= nbuf; i++) {
      line = buf[i]
      if (line ~ /^[ \t]*(#.*)?$/) continue
      n = ind(line)
      if (in_env && n <= kcol) in_env = 0
      if (in_env) {
        v = line
        sub(/^ +/, "", v)
        k = v
        sub(/:.*/, "", k)
        sub(/^[^:]*: */, "", v)
        gsub(/^['"]|['"]$/, "", v)
        print k "=" v
      }
      if (n == kcol && line ~ /^ +env: *$/) in_env = 1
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
