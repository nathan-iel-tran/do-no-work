function ind(s) { match(s, /^ */); return RLENGTH }
function clean(v) {
  sub(/[ \t]+#.*$/, "", v)
  sub(/[ \t]+$/, "", v)
  if (v ~ /^".*"$/ || v ~ /^'.*'$/) v = substr(v, 2, length(v) - 2)
  return v
}
function flush(   i, kcol, v, line, text, n, hit, on, run_ind, bi, sel, action, out) {
  if (nbuf == 0) return
  kcol = stepind + 2
  match(buf[1], /^ *- /)
  buf[1] = substr(buf[1], 1, RLENGTH - 2) "  " substr(buf[1], RLENGTH + 1)
  for (i = 1; i <= nbuf; i++) {
    if (buf[i] ~ /\.mcp\.json|CLAUDE\.local\.md/) hit = 1
    if (ind(buf[i]) != kcol) continue
    if (buf[i] ~ /^ +id: */) { v = buf[i]; sub(/^ +id: */, "", v); sel = (clean(v) == id) }
    if (buf[i] ~ /^ +uses: *anthropics\/claude-code-action/) action = 1
  }
  if (sel && action) selected_job = job_of_step
  if (!action && hit) {
    on = 0
    for (i = 1; i <= nbuf; i++) {
      line = buf[i]
      n = ind(line)
      if (on && line !~ /^[ \t]*$/ && n <= run_ind) on = 0
      if (on) {
        if (bi < 0) bi = n
        out = out substr(line, bi + 1) "\n"
      } else if (n == kcol && line ~ /^ +run: *[|>][-+]? *$/) {
        on = 1; run_ind = n; bi = -1
      } else if (n == kcol && line ~ /^ +run: +[^|>]/) {
        text = line
        sub(/^ +run: +/, "", text)
        out = out text "\n"
      }
    }
    nsteps++
    step_job[nsteps] = job_of_step
    step_out[nsteps] = out
  }
  nbuf = 0
}
{
  blank = ($0 ~ /^[ \t]*(#.*)?$/)
  n = ind($0)
  if (in_steps && !blank) {
    if (n < stepind || (n == stepind && $0 !~ /^ *- /)) { flush(); in_steps = 0 }
    else if (n == stepind) { flush(); job_of_step = job }
  }
  if (!in_steps && !blank) {
    if (awaiting && $0 ~ /^ *- /) { stepind = n; in_steps = 1; job_of_step = job }
    awaiting = ($0 ~ /^ *steps: *$/)
  }
  if (in_steps) buf[++nbuf] = $0
  if (!blank) {
    if (n == 0) { injobs = ($0 ~ /^jobs: *$/); jobind = -1 }
    else if (injobs) {
      if (jobind < 0) jobind = n
      if (n == jobind) job++
    }
  }
}
END {
  flush()
  for (i = 1; i <= nsteps; i++) if (step_job[i] == selected_job && selected_job != "") printf "%s", step_out[i]
}
