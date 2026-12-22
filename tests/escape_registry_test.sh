#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

EXEMPT_ENGINEER_UNTIL_5D='team-dispatch|"$ROLE_AGENT"'
EXEMPT_MECHANIC_UNTIL_7='team-mechanic|mechanic'
EXEMPT_LIBRARIAN_UNTIL_6='team-librarian|librarian'
CONFINED_FILES="team-security"

cat >"$TMP/sites.awk" <<'EOF'
function open_heredoc(s,   t, d) {
  t = s
  gsub(/<<</, "", t)
  if (!match(t, /<<-?[ \t]*["']?[A-Za-z_][A-Za-z_0-9]*/)) return ""
  d = substr(t, RSTART, RLENGTH)
  sub(/^<<-?[ \t]*["']?/, "", d)
  return d
}
function header(s,   t) {
  if (match(s, /^[A-Za-z_][A-Za-z0-9_-]*[ \t]*\(\)/)) {
    t = substr(s, RSTART, RLENGTH)
    sub(/[ \t]*\(\)$/, "", t)
    return t
  }
  if (match(s, /^function[ \t]+[A-Za-z_][A-Za-z0-9_-]*/)) {
    t = substr(s, RSTART, RLENGTH)
    sub(/^function[ \t]+/, "", t)
    return t
  }
  return ""
}
mode == "code" {
  if (delim != "") {
    u = $0
    sub(/^[ \t]+/, "", u)
    if (u == delim) delim = ""
    next
  }
  h = header($0)
  if (h != "") fn = h
  if ($0 !~ /^[ \t]*#/) {
    t = $0
    gsub(/\t/, " ", t)
    print NR "\t" fn "\t" t
  }
  delim = open_heredoc($0)
  if ($0 ~ /^\}/ || (h != "" && $0 ~ /[{].*[}][ \t]*$/)) fn = ""
  next
}
{
  if (delim != "") {
    u = $0
    sub(/^[ \t]+/, "", u)
    if (u == delim) delim = ""
    next
  }
  if (buf == "") {
    start = NR
    if ($0 ~ /^[ \t]*#/) next
  }
  line = $0
  cont = (line ~ /\\$/)
  if (cont) sub(/\\$/, "", line)
  buf = buf " " line
  if (cont) next
  copy = buf
  n = gsub(/(^|[ \t;&|(`"'])["']?claude["']?[ \t]+-/, "&", copy)
  if (n > 0 && buf !~ /claude[ \t]+(-v|-h|--version|--help)([ \t]|$)/) print FILENAME "\t" start "\t" NR "\t" n "\t" buf
  delim = open_heredoc(buf)
  buf = ""
}
END { if (delim != "") print FILENAME "\t" NR "\t" NR "\t0\tOPEN-HEREDOC" }
EOF

cat >"$TMP/argv.awk" <<'EOF'
BEGIN {
  n = split("-p --strict-mcp-config --disable-slash-commands --no-session-persistence", a, " ")
  for (j = 1; j <= n; j++) OKB[a[j]] = 1
  n = split("--agent --permission-mode --tools --setting-sources --settings --agents --max-turns --output-format --json-schema", a, " ")
  for (j = 1; j <= n; j++) OKV[a[j]] = 1
  ntok = 0
}
{ gsub(/\t/, " "); text = text " " $0 }
function err(m) { print "err\t" m }
function add(u, r, b) { ntok++; U[ntok] = u; R[ntok] = r; B[ntok] = b }
function tokenise(s,   i, len, c, c2, q, u, r, b, intok) {
  len = length(s); q = ""; intok = 0; u = ""; r = ""; b = 0
  for (i = 1; i <= len; i++) {
    c = substr(s, i, 1)
    if (q == "") {
      if (c == " ") {
        if (intok) { add(u, r, b); u = ""; r = ""; b = 0; intok = 0 }
        continue
      }
      intok = 1
      if (c == "\"" || c == "'") { q = c; r = r c; continue }
      if (c == "\\") { i++; c2 = substr(s, i, 1); r = r c c2; u = u c2; continue }
      if (index("$`*?[{~;&|<>()", c) > 0) b = 1
      r = r c; u = u c
    } else if (q == "'") {
      r = r c
      if (c == "'") q = ""; else u = u c
    } else {
      if (c == "\"") { q = ""; r = r c; continue }
      if (c == "\\") {
        c2 = substr(s, i + 1, 1)
        if (index("$`\"\\", c2) > 0) { i++; r = r c c2; u = u c2; continue }
      }
      r = r c; u = u c
    }
  }
  if (q != "") return 0
  if (intok) add(u, r, b)
  return 1
}
function value_check(f, u, r, b) {
  if (b) err("the value of " f " expands in the shell: " r)
  if (index(u, "$(") > 0 || index(u, "`") > 0) err("the value of " f " runs a command: " r)
  if (substr(u, 1, 1) == "-") err("the value of " f " looks like a flag: " r)
  if (f == "--permission-mode" && u != "dontAsk") err("--permission-mode must be dontAsk, not " u)
  if (f == "--setting-sources" && u != "") err("--setting-sources must be empty, not " u)
  if (f == "--tools" && u != "" && u != "Read,Grep,Glob") err("--tools must be empty or Read,Grep,Glob, not " u)
  if (f == "--max-turns" && u !~ /^[0-9]+$/) err("--max-turns must be a number, not " u)
  if (f == "--output-format" && u != "json" && u != "text") err("--output-format must be json or text, not " u)
  if (f == "--agent" && u !~ /^[A-Za-z0-9_-]+$/ && u !~ /^[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?$/) err("--agent must be a name or one quoted variable, not " u)
  if ((f == "--settings" || f == "--agents" || f == "--json-schema") && u == "") err(f " has an empty value")
}
END {
  if (!tokenise(text)) { err("an unbalanced quote in the claude call"); exit }
  k = 0
  for (i = 1; i <= ntok; i++) if (U[i] == "claude") { k = i; break }
  if (!k) { err("cannot find the claude command word"); exit }
  if (k > 1 && U[k - 1] == "team_run_isolated" && R[k - 1] == U[k - 1] && !B[k - 1]) print "isolated"
  for (i = 1; i < k; i++) if (U[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ && U[i] !~ /^DNW_[A-Z0-9_]*=/) err("the call sets " U[i] " before claude, only DNW_ variables may be set there")
  i = k + 1
  while (i <= ntok) {
    f = U[i]
    if (B[i]) { err("the token " R[i] " expands in the shell and can add flags"); i++; continue }
    if (f in OKB) {
      if (f in seen) err("a second " f)
      seen[f] = 1
      print "flag\t" f
      i++
      continue
    }
    if (f in OKV) {
      if (f in seen) err("a second " f)
      seen[f] = 1
      if (i + 1 > ntok) { err(f " has no value"); break }
      i++
      value_check(f, U[i], R[i], B[i])
      print "val\t" f "\t" U[i]
      i++
      continue
    }
    eq = index(f, "=")
    if (eq > 0 && (substr(f, 1, eq - 1) in OKV)) err(R[i] " must be written as two words, not with =")
    else err(R[i] " is not an allowed flag")
    i++
  }
}
EOF

cat >"$TMP/check.awk" <<'EOF'
{ cnt++; LN[cnt] = $1 + 0; FN[cnt] = $2; TX[cnt] = $3 }
function die(m) { print m; failed = 1 }
function unq(s) { gsub(/["']/, "", s); return s }
function cmdpos(j,   p) {
  if (j == 1) return 1
  p = FLD[j - 1]
  if (p == "if" || p == "then" || p == "do" || p == "else" || p == "while" || p == "until" || p == "!" || p == "{" || p == "(" || p == "&&" || p == "||" || p == ";") return 1
  return (p ~ /(;|&&|[|][|])$/)
}
function word(j,   g) { g = FLD[j]; sub(/[;)}]+$/, "", g); return g }
function site_idx(   i) {
  for (i = 1; i <= cnt; i++) if (LN[i] >= start) return i
  return 0
}
function occurrences(s, w,   n, p) {
  n = 0
  while ((p = index(s, w)) > 0) { n++; s = substr(s, p + length(w)) }
  return n
}
function path_vars(   s, nv, tok, name, ob, cb) {
  if (path !~ "^[A-Za-z0-9_./${}-]+$") { die("the path " path " holds characters other than letters, digits, _ . / - and variable names"); return 0 }
  s = path; nv = 0
  while (match(s, /[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?/)) {
    tok = substr(s, RSTART, RLENGTH)
    ob = (substr(tok, 2, 1) == "{"); cb = (substr(tok, length(tok), 1) == "}")
    if (ob != cb) { die("the path " path " has an unbalanced brace"); return 0 }
    name = tok
    gsub(/[${}]/, "", name)
    nv++; V[nv] = name
    s = substr(s, 1, RSTART - 1) "@" substr(s, RSTART + RLENGTH)
  }
  if (index(s, "$") > 0 || index(s, "{") > 0 || index(s, "}") > 0) { die("the path " path " has an expansion other than a plain variable"); return 0 }
  if (index(s, "..") > 0) { die("the path " path " has .."); return 0 }
  if (nv == 0) { die("the path " path " has no variable, so it is not a directory this script made"); return 0 }
  return nv
}
function template_var(rhs, ln,   tm, tpl, p) {
  tm = rhs
  sub(/^"[$][(]mktemp -d[ ]*/, "", tm)
  if (substr(tm, 1, 1) == ")") return ""
  if (substr(tm, 1, 1) != "\"") { die("the mktemp template on line " ln " is not a quoted string"); return "" }
  tpl = substr(tm, 2)
  p = index(tpl, "\"")
  tpl = substr(tpl, 1, p - 1)
  if (index(tpl, "${TMPDIR:-/tmp}/") == 1) return ""
  if (match(tpl, /^[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?\//)) {
    tpl = substr(tpl, RSTART, RLENGTH)
    gsub("[${}/]", "", tpl)
    return tpl
  }
  die("the mktemp template on line " ln " is neither under ${TMPDIR:-/tmp} nor under a directory variable this script made")
  return ""
}
function vars_check(   nv, k, v, i, t, rhs, mt, mk, tv) {
  nv = path_vars()
  if (!nv) return
  for (k = 1; k <= nv; k++) SEEN[V[k]] = 1
  for (k = 1; k <= nv; k++) {
    v = V[k]; mk = 0
    for (i = 1; i <= cnt; i++) {
      t = TX[i]
      while (match(t, "(^|[^A-Za-z0-9_$])" v "[+]?=")) {
        mt = substr(t, RSTART, RLENGTH)
        rhs = substr(t, RSTART + RLENGTH)
        if (index(mt, "+") > 0) die(v " is appended to on line " LN[i])
        else if (rhs ~ /^""([ ;&|)]|$)/ || rhs ~ /^''([ ;&|)]|$)/) mk = mk
        else if (rhs ~ /^"[$][(]mktemp -d[ )]/) {
          mk++
          tv = template_var(rhs, LN[i])
          if (tv != "" && !(tv in SEEN)) { SEEN[tv] = 1; nv++; V[nv] = tv }
        }
        else die(v " is assigned something other than empty or a fresh mktemp -d directory on line " LN[i])
        t = rhs
      }
      if (TX[i] ~ /(^|[ ;&|(])(read|mapfile|readarray|unset|getopts|let|eval|declare|typeset|for)[ ]|(^|[ ;&|(])printf[ ]+-v[ ]|(^|[ ;&|(])local[ ]+-[a-zA-Z]*n/ && match(TX[i], "(^|[^A-Za-z0-9_${])" v "([^A-Za-z0-9_]|$)")) die(v " is changed by a read, for, unset, printf -v, eval or nameref on line " LN[i])
    }
    if (mk == 0) die(v " is never assigned a fresh mktemp -d directory in this file")
  }
}
function shadowed(name,   i) {
  for (i = 1; i <= cnt; i++) if (FN[i] == name) return 1
  return 0
}
function files_check(   si, sf, call, cagent, ckind, i, j, n) {
  si = site_idx()
  if (!si) { die("cannot find the claude call"); return }
  if (shadowed("team_pass_files")) { die("this file defines its own team_pass_files"); return }
  sf = FN[si]; call = 0
  for (i = 1; i <= cnt && LN[i] < start; i++) {
    if (FN[i] != sf) continue
    n = split(TX[i], FLD, " ")
    for (j = 1; j <= n; j++) {
      if (FLD[j] == "team_pass_files" && cmdpos(j) && unq(FLD[j + 2]) == dir) { call = i; cagent = unq(FLD[j + 1]); ckind = FLD[j + 3]; sub(/[;)}]+$/, "", ckind) }
    }
  }
  if (!call) { die("no team_pass_files call for " dir " before the claude call in its function; a comment, a string or another function does not count"); return }
  if (cagent != agent) die("team_pass_files builds the card for " cagent " but the pass runs --agent " agent)
  if (need != "" && ckind != need) die("the last team_pass_files for " dir " is " ckind ", not " need)
  for (i = call + 1; i <= cnt && LN[i] < start; i++)
    if (index(TX[i], "pass-settings.json") > 0 || index(TX[i], "pass-agents.json") > 0) die("line " LN[i] " writes a pass file again after team_pass_files")
}
function lone_mention(   i, hits, w) {
  hits = 0; w = 0
  for (i = 1; i <= cnt; i++) {
    if (LN[i] >= start && LN[i] <= stop) continue
    if (index(TX[i], path) > 0) { hits++; w = i }
  }
  if (hits != 1) { die(path " is named on " hits " lines outside the claude call, it must be exactly one, the writer"); return 0 }
  return w
}
function called_before(name, sf,   i, j, n) {
  for (i = 1; i <= cnt && LN[i] < start; i++) {
    if (FN[i] != sf) continue
    n = split(TX[i], FLD, " ")
    for (j = 1; j <= n; j++) if (word(j) == name && cmdpos(j)) return 1
  }
  return 0
}
function settings_check(   si, sf, w, t, wf) {
  si = site_idx()
  if (!si) { die("cannot find the claude call"); return }
  sf = FN[si]
  w = lone_mention()
  if (!w) return
  t = TX[w]
  if (index(t, ">" path) == 0 && index(t, ">\"" path) == 0 && index(t, "> \"" path) == 0 && index(t, "> " path) == 0) die("the line that names " path " does not write it with a redirect")
  if (index(t, "jq -n '{disableAllHooks: true") == 0) die("the settings writer must be jq -n '{disableAllHooks: true, ...}'")
  if (occurrences(t, "disableAllHooks") != 1) die("disableAllHooks must appear once in the settings writer")
  if (index(t, "blockReadsOutsideWorkingDirectories: true") == 0) die("the settings writer lacks blockReadsOutsideWorkingDirectories: true")
  if (index(t, "Read(~/**)") == 0) die("the settings writer lacks the Read(~/**) deny")
  wf = FN[w]
  if (wf == sf && LN[w] < start) return
  if (wf != "" && called_before(wf, sf)) return
  die("the settings writer on line " LN[w] " does not run before the claude call: it is after it or in a function the claude call's function never calls")
}
function agents_check(   si, sf, w, n, j, ok) {
  si = site_idx()
  if (!si) { die("cannot find the claude call"); return }
  if (shadowed("team_pass_agents")) { die("this file defines its own team_pass_agents"); return }
  sf = FN[si]
  w = lone_mention()
  if (!w) return
  if (FN[w] != sf || LN[w] >= start) { die("the agents writer on line " LN[w] " is not before the claude call in the same function"); return }
  n = split(TX[w], FLD, " "); ok = 0
  for (j = 1; j <= n; j++) if (FLD[j] == "team_pass_agents" && cmdpos(j) && unq(FLD[j + 1]) == agent && unq(FLD[j + 2]) == path) ok = 1
  if (!ok) die("the line that names " path " is not team_pass_agents " agent " " path)
}
END {
  if (mode == "vars") vars_check()
  else if (mode == "files") files_check()
  else if (mode == "settings") settings_check()
  else if (mode == "agents") agents_check()
  else die("unknown mode " mode)
  exit failed + 0
}
EOF

site_list() {
  local f
  for f in "$1"/*; do
    [ -f "$f" ] || continue
    awk -f "$TMP/sites.awk" "$f"
  done
}

fact() {
  printf '%s\n' "$FACTS" | awk -F'\t' -v k="$1" -v n="$2" '$1 == k && $2 == n { if (!f) print $3; f = 1 } END { exit !f }'
}

chk() {
  local mode="$1" vflags=() kv
  shift
  for kv in "$@"; do vflags+=(-v "$kv"); done
  awk -F'\t' -v "mode=$mode" "${vflags[@]}" -f "$TMP/check.awk" "$TMP/code.tsv"
}

verdict() {
  local file="$1" start="$2" stop="$3" opts="$4" msg tools s a ag dir f
  awk -v mode=code -f "$TMP/sites.awk" "$file" >"$TMP/code.tsv"
  FACTS="$(printf '%s' "$opts" | awk -f "$TMP/argv.awk")"
  printf '%s\n' "$FACTS" | grep -qx isolated && return 0
  msg="$(printf '%s\n' "$FACTS" | awk -F'\t' '$1 == "err" { print $2; exit }')"
  [ -z "$msg" ] || { echo "$msg"; return 1; }
  for f in --permission-mode --setting-sources --settings --agents --agent --tools; do
    fact val "$f" >/dev/null || { echo "no $f"; return 1; }
  done
  fact flag --strict-mcp-config >/dev/null || { echo "no --strict-mcp-config"; return 1; }
  tools="$(fact val --tools)"
  s="$(fact val --settings)"
  a="$(fact val --agents)"
  ag="$(fact val --agent)"
  printf '%s' "$ag" | grep -Eq '^[A-Za-z0-9_-]+$' || { echo "--agent $ag must be a literal agent name"; return 1; }
  [ "$s" != "$a" ] || { echo "--settings and --agents point at the same file"; return 1; }
  chk vars "path=$s" || return 1
  chk vars "path=$a" || return 1
  if [ -z "$tools" ]; then
    [ "${s##*/}" = pass-settings.json ] && [ "${a##*/}" = pass-agents.json ] && [ "${s%/*}" = "${a%/*}" ] || { echo "a no-tool pass takes --settings <dir>/pass-settings.json and --agents <dir>/pass-agents.json from one team_pass_files call"; return 1; }
    dir="${s%/*}"
    chk files "dir=$dir" "agent=$ag" "start=$start" need=notools || return 1
    return 0
  fi
  case " $CONFINED_FILES " in *" ${file##*/} "*) ;; *) echo "--tools $tools is not allowed outside the registered confined files"; return 1 ;; esac
  chk settings "path=$s" "start=$start" "stop=$stop" || return 1
  chk agents "path=$a" "agent=$ag" "start=$start" "stop=$stop" || return 1
}

exempt_match() {
  local e="$1" file="$2" opts="$3" agent
  agent="${opts#* --agent }"
  agent="${agent%% *}"
  [ "${e%%|*}" = "${file##*/}" ] && [ "${e#*|}" = "$agent" ]
}

registry_check() {
  local dir="$1" status=0 file line stop count cmd opts why e matched
  shift
  local exempt=("$@") hits=() i=0
  for e in ${exempt[@]+"${exempt[@]}"}; do hits+=(0); done
  while IFS="$(printf '\t')" read -r file line stop count cmd; do
    [ -n "$file" ] || continue
    if [ "$cmd" = OPEN-HEREDOC ]; then
      echo "FAIL $file: a heredoc is still open at the end of the file"
      status=1
      continue
    fi
    opts="${cmd%% -- *} "
    if [ "$count" -gt 1 ]; then
      echo "FAIL $file:$line: two claude call sites on one command"
      status=1
      continue
    fi
    why=""
    why="$(verdict "$file" "$line" "$stop" "$opts")" || true
    matched=""
    i=0
    for e in ${exempt[@]+"${exempt[@]}"}; do
      if exempt_match "$e" "$file" "$opts"; then
        hits[$i]=$((hits[i] + 1))
        matched="$e"
      fi
      i=$((i + 1))
    done
    if [ -n "$matched" ]; then
      [ -n "$why" ] || { echo "FAIL $file:$line: exemption $matched is stale, the site passes without it"; status=1; }
      continue
    fi
    [ -z "$why" ] || { echo "FAIL $file:$line: $why"; status=1; }
  done < <(site_list "$dir")
  i=0
  for e in ${exempt[@]+"${exempt[@]}"}; do
    [ "${hits[$i]}" -eq 1 ] || { echo "FAIL exemption $e matches ${hits[$i]} sites, expected 1"; status=1; }
    i=$((i + 1))
  done
  return "$status"
}

passes() { registry_check "$@" >"$TMP/out" 2>&1 || { cat "$TMP/out" >&2; return 1; }; }
fails() { ! registry_check "$@" >"$TMP/out" 2>&1; }
names() { has "$(cat "$TMP/out")" "$1"; }

NL=$'\n'
MK='  pdir="$(mktemp -d)"'
PRE="$MK$NL  team_pass_files a \"\$pdir\" notools"
SA='--settings "$pdir/pass-settings.json" --agents "$pdir/pass-agents.json"'
site() { printf '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config %s -- "$p"' "$*"; }
GOOD="$(site '--tools ""' '--setting-sources ""' "$SA")"
fixture() {
  local d="$TMP/$1"
  shift
  rm -rf "$d"
  mkdir -p "$d"
  printf '%s\n' "$@" >"$d/x"
  printf '%s' "$d"
}
extra() {
  local d
  d="$(fixture "$1" "$PRE" "$(site '--tools ""' '--setting-sources ""' "$SA" "$3")")"
  check "$2" fails "$d"
}

echo "-- fixture call sites"
d="$(fixture good "$PRE" "$GOOD")"
check "a no-tool pass with the setting flags passes" passes "$d"
d="$(fixture rgg 'echo start' '  claude -p --agent reviewer --permission-mode dontAsk --allowedTools "Read Grep Glob" --add-dir "$io" -- "$p"')"
check "Read Grep Glob with no confinement fails" fails "$d"
check "the failure names the file and line" names "$d/x:2"
d="$(fixture notools "$PRE" "$(site '--setting-sources ""' "$SA")")"
check "a site with no --tools \"\" fails" fails "$d"
d="$(fixture nosrc "$PRE" "$(site '--tools ""' "$SA")")"
check "a no-tool site without --setting-sources \"\" fails" fails "$d"
d="$(fixture nomcp "$PRE" "${GOOD/ --strict-mcp-config/}")"
check "a no-tool site without --strict-mcp-config fails" fails "$d"
d="$(fixture nodont "$PRE" "${GOOD/ --permission-mode dontAsk/}")"
check "a no-tool site without --permission-mode fails" fails "$d"
d="$(fixture nosettings "$PRE" "$(site '--tools ""' '--setting-sources ""' '--agents "$pdir/pass-agents.json"')")"
check "a no-tool site without --settings fails" fails "$d"
d="$(fixture noagents "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$pdir/pass-settings.json"')")"
check "a no-tool site without --agents fails" fails "$d"
extra allowed "--tools \"\" next to --allowedTools fails" '--allowedTools "Read"'
extra adddir "--tools \"\" next to --add-dir fails" '--add-dir "$io"'
extra twotools "a second --tools fails" '--tools "Read"'
extra twosrc "a second --setting-sources fails" '--setting-sources "user"'
extra twoset "a second --settings fails" '--settings "$pdir/pass-settings.json"'
extra twoagents "a second --agents fails" '--agents "$pdir/pass-agents.json"'
extra twoagent "a second --agent fails" '--agent b'
extra twomcp "a repeated --strict-mcp-config fails" '--strict-mcp-config'
d="$(fixture inprompt "$PRE" '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config '"$SA"' -- "use --tools \"\" --setting-sources \"\""')"
check "flags inside the prompt string do not count" fails "$d"
d="$(fixture two "$PRE" "  $GOOD ; claude -p --agent b --allowedTools Read -- x")"
check "two call sites on one command fail" fails "$d"
d="$(fixture here 'cat <<<"x"' '  claude -p --agent a --allowedTools Read -- "$p"')"
check "a here-string does not hide the next site" fails "$d"
d="$(fixture heredoc 'usage() {' '  cat <<'"'"'EOF'"'"'' 'Runs `claude -p --agent x --allowedTools Read` once.' 'EOF' "$PRE" "$GOOD" '}')"
check "prose inside a heredoc is not a call site" passes "$d"
d="$(fixture open 'cat <<EOF' "$PRE" "$GOOD")"
check "a heredoc open at the end of the file fails" fails "$d"
d="$(fixture multi "$PRE" '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config \' '    --tools "" --setting-sources "" \' '    --settings "$pdir/pass-settings.json" --agents "$pdir/pass-agents.json" -- "$p"')"
check "a call split over continuation lines is read as one" passes "$d"
d="$(fixture nodash "$PRE" '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --setting-sources "" '"$SA"' "$p"')"
check "a call with no -- before its prompt fails" fails "$d"
d="$(fixture quotedcmd "$PRE" '  "claude" -p --agent a --allowedTools Read -- "$p"')"
check "a quoted command name is still a call site" fails "$d"

echo "-- the allowed flags"
CHIEF="$(site '--tools ""' '--disable-slash-commands' '--setting-sources ""' "$SA" '--max-turns 4 --no-session-persistence --output-format json --json-schema "$schema"')"
d="$(fixture chief "$PRE" "$CHIEF")"
check "the chief flag set passes" passes "$d"
QOK="  claude \"-p\" --agent a --permission-mode dontAsk \"--strict-mcp-config\" '--tools' \"\" \"--setting-sources\" '' $SA -- \"\$p\""
d="$(fixture quotedok "$PRE" "$QOK")"
check "quotes around an allowed flag or value are stripped, not rejected" passes "$d"
extra turns "--max-turns that is not a number fails" '--max-turns four'
extra format "--output-format stream-json fails" '--output-format stream-json'
extra twoschema "a second --json-schema fails" '--json-schema a --json-schema b'
extra novalue "a value flag with no value fails" '--max-turns'
extra flagvalue "a value that looks like a flag fails" '--json-schema --plugin-dir'
extra print "an unlisted flag fails" '--print'
extra dupbare "a repeated bare flag fails" '--no-session-persistence --no-session-persistence'
d="$(fixture agentvar "$PRE" '  claude -p --agent $A --permission-mode dontAsk --strict-mcp-config --tools "" --setting-sources "" '"$SA"' -- "$p"')"
check "an unquoted variable as the --agent value fails" fails "$d"
d="$(fixture agentvar2 "$PRE" '  claude -p --agent "$ROLE_AGENT" --permission-mode dontAsk --strict-mcp-config --tools "" --setting-sources "" '"$SA"' -- "$p"')"
check "a pass whose agent is a variable cannot be matched to its card and fails" fails "$d"
d="$(fixture unquotedset "$PRE" '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --setting-sources "" --settings $pdir/pass-settings.json --agents "$pdir/pass-agents.json" -- "$p"')"
check "an unquoted --settings value fails" fails "$d"

echo "-- = forms"
extra eqset "--settings=PATH after the setting flags fails" '--settings="$wt/.claude/settings.local.json"'
check "the failure names --settings" names "--settings"
extra eqsrc "--setting-sources=user,project after the setting flags fails" '--setting-sources=user,project'
check "the failure names --setting-sources" names "--setting-sources"
extra eqagents "--agents=PATH after the setting flags fails" '--agents="$wt/agents.json"'
extra eqplugin "--plugin-dir=PATH fails" '--plugin-dir="$wt/p"'
extra eqallowed "--allowedTools=Read fails" '--allowedTools=Read'
extra eqtools "--tools=Read after --tools \"\" fails" '--tools=Read'
extra eqmcp "--mcp-config=PATH fails" '--mcp-config="$wt/m.json"'
d="$(fixture eqonly "$PRE" '  claude -p --agent=a --permission-mode=dontAsk --strict-mcp-config --tools= --setting-sources= --settings="$pdir/pass-settings.json" --agents="$pdir/pass-agents.json" -- "$p"')"
check "a site written only with = forms fails" fails "$d"

echo "-- quoted flags"
extra qplugin "\"--plugin-dir\" \"\$wt/p\" fails" '"--plugin-dir" "$wt/p"'
check "the failure names --plugin-dir" names "--plugin-dir"
extra qset "\"--settings\" \"\$wt/x.json\" fails" '"--settings" "$wt/x.json"'
extra qallowed "'--allowedTools' Read fails" "'--allowedTools' Read"
extra qadd "\"--add-dir\" \"\$wt\" fails" '"--add-dir" "$wt"'
extra qmcp "'--mcp-config' PATH fails" "'--mcp-config' \"\$wt/m.json\""
extra qsrc "\"--setting-sources\" \"user\" fails" '"--setting-sources" "user"'
extra qbypass "\"--dangerously-skip-permissions\" fails" '"--dangerously-skip-permissions"'
extra qsplit "a flag split by quotes inside one word fails" '--plug"in-dir" "$wt/p"'
extra qesc "a backslash inside a flag name is read as the flag and fails" '--plugin\-dir "$wt/p"'

d="$(fixture qonly "$PRE" "$(site '--tools ""' '--setting-sources ""' '"--settings" "$wt/x.json"' '--agents "$pdir/pass-agents.json"')")"
check "a quoted --settings that replaces the real one fails" fails "$d"
check "the failure names the unassigned variable" names "wt"
d="$(fixture qagentsonly "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$pdir/pass-settings.json"' "'--agents' \"\$wt/a.json\"")")"
check "a quoted --agents that replaces the real one fails" fails "$d"
d="$(fixture eqsrconly "$PRE" "$(site '--tools ""' '--setting-sources=user,project' "$SA")")"
check "--setting-sources=user,project in place of --setting-sources \"\" fails" fails "$d"
check "the failure names --setting-sources" names "--setting-sources"

echo "-- flags that load or approve more"
extra plugin "--plugin-dir fails" '--plugin-dir "$wt/p"'
extra skip "--dangerously-skip-permissions fails" '--dangerously-skip-permissions'
extra allowskip "--allow-dangerously-skip-permissions fails" '--allow-dangerously-skip-permissions'
d="$(fixture bypass "$PRE" "${GOOD/dontAsk/bypassPermissions}")"
check "--permission-mode bypassPermissions fails" fails "$d"
d="$(fixture accept "$PRE" "${GOOD/dontAsk/acceptEdits}")"
check "a permission mode other than dontAsk fails" fails "$d"
d="$(fixture toolsread "$PRE" "$(site '--tools "Read"' '--setting-sources ""' "$SA")")"
check "--tools \"Read\" outside the confined files fails" fails "$d"

echo "-- flags added through the shell"
d="$(fixture arr "$PRE" '  extra=(--plugin-dir "$wt/p")' "$(site '--tools ""' '--setting-sources ""' "$SA" '"${extra[@]}"')")"
check "an array expanded before -- fails" fails "$d"
extra unquotedvar "an unquoted \$EXTRA fails" '$EXTRA'
check "the failure says the token expands" names "expands in the shell"
extra quotedvar "a quoted \"\$EXTRA\" fails" '"$EXTRA"'
extra bracevar "an unquoted \${EXTRA[@]} fails" '${EXTRA[@]}'
extra subst "a command substitution fails" '$(printf %s --plugin-dir)'
extra backtick "a backtick substitution fails" '`printf %s --plugin-dir`'
extra globbed "a glob in the flag position fails" '--plugin-di?'
extra substval "a command substitution inside a value fails" '--json-schema "$(cat "$wt/s")"'
extra hidden "a quoted -- cannot end the flag list early" "--json-schema ' -- ' --plugin-dir \"\$wt/p\""
d="$(fixture envprefix "$PRE" "  CLAUDE_CONFIG_DIR=\"\$wt\" $GOOD")"
check "a CLAUDE_ environment variable set in front of the call fails" fails "$d"
d="$(fixture envprefix2 "$PRE" "  env ANTHROPIC_BASE_URL=x ${GOOD# }")"
check "an ANTHROPIC_ environment variable set through env fails" fails "$d"
d="$(fixture envprefix3 "$PRE" "  HOME=\"\$pdir\" $GOOD")"
check "HOME set in front of the call fails" fails "$d"
d="$(fixture envprefix4 "$PRE" "  env PATH=\"\$pdir:\$PATH\" ${GOOD# }")"
check "PATH set through env in front of the call fails" fails "$d"
d="$(fixture envok "$PRE" "  env -u CLAUDECODE DNW_TEAM_ROLE=x ${GOOD# }")"
check "env -u CLAUDECODE and a DNW_ variable in front of the call pass" passes "$d"
d="$(fixture opjoin "$PRE" "$(site '--tools ""' '--setting-sources ""' "$SA" '--json-schema "$s";--plugin-dir')")"
check "a shell operator glued to a value fails" fails "$d"
d="$(fixture redirect "$PRE" "$(site '--tools ""' '--setting-sources ""' "$SA" '--json-schema "$s">/dev/null')")"
check "a redirect glued to a value fails" fails "$d"

echo "-- where --settings and --agents come from"
d="$(fixture runsettings "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$wt/.claude/settings.local.json"' '--agents "$pdir/pass-agents.json"')")"
check "a --settings file a run could have written fails" fails "$d"
check "the failure names the unassigned variable" names "wt"
d="$(fixture runagents "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$pdir/pass-settings.json"' '--agents "$wt/agents.json"')")"
check "an --agents file a run could have written fails" fails "$d"
d="$(fixture otherdir "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$other/pass-settings.json"' '--agents "$pdir/pass-agents.json"')")"
check "a --settings path outside the team_pass_files directory fails" fails "$d"
d="$(fixture literal "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings /tmp/pass-settings.json' '--agents /tmp/pass-agents.json')")"
check "a literal path with no variable fails" fails "$d"
d="$(fixture dotdot "$PRE" "$(site '--tools ""' '--setting-sources ""' '--settings "$pdir/../pass-settings.json"' '--agents "$pdir/../pass-agents.json"')")"
check "a path with .. fails" fails "$d"
d="$(fixture filesagents "$MK" '  team_pass_files a "$pdir" files' "$GOOD")"
check "agents built with the card's tools cannot back a no-tool pass" fails "$d"
d="$(fixture lastwins "$PRE" '  team_pass_files a "$pdir" files' "$GOOD")"
check "a later team_pass_files files call replaces the notools card and fails" fails "$d"
d="$(fixture otheragent "$MK" '  team_pass_files b "$pdir" notools' "$GOOD")"
check "a team_pass_files call for another agent fails" fails "$d"
d="$(fixture jqwriter "$MK" "  jq -n '{disableAllHooks: true}' >\"\$pdir/pass-settings.json\"" '  team_pass_agents a "$pdir/pass-agents.json" notools' "$GOOD")"
check "a no-tool pass backed only by a hand-written settings file and agents call fails" fails "$d"

d="$(fixture nofalse "$MK" "  jq -n '{disableAllHooks: false, hooks: {}}' >\"\$pdir/pass-settings.json\"" '  team_pass_agents a "$pdir/pass-agents.json" notools' "$GOOD")"
check "a no-tool pass whose settings writer says disableAllHooks: false fails" fails "$d"
d="$(fixture nocomment "$MK" '  # disableAllHooks: true' "  jq -n '{}' >\"\$pdir/pass-settings.json\"" '  team_pass_agents a "$pdir/pass-agents.json" notools' "$GOOD")"
check "a comment naming disableAllHooks does not back a weak settings writer" fails "$d"

echo "-- the team_pass_files call must be a real, earlier, uncontested call"
d="$(fixture reassign "$PRE" '  pdir="$wt"' "$GOOD")"
check "the directory variable reassigned after team_pass_files fails" fails "$d"
check "the failure names the variable" names "pdir"
d="$(fixture reassign2 "$MK" '  pdir="$wt"' '  team_pass_files a "$pdir" notools' "$GOOD")"
check "the directory variable assigned a non-mktemp value before the call fails" fails "$d"
d="$(fixture appended "$PRE" '  pdir+=/x' "$GOOD")"
check "the directory variable appended to fails" fails "$d"
d="$(fixture readvar "$PRE" '  read -r pdir' "$GOOD")"
check "the directory variable changed by read fails" fails "$d"
d="$(fixture forvar "$PRE" '  for pdir in "$wt"; do :; done' "$GOOD")"
check "the directory variable changed by a for loop fails" fails "$d"
d="$(fixture printfv "$PRE" '  printf -v pdir %s "$wt"' "$GOOD")"
check "the directory variable changed by printf -v fails" fails "$d"
d="$(fixture nameref "$PRE" '  local -n pdir=wt' "$GOOD")"
check "the directory variable turned into a nameref fails" fails "$d"
d="$(fixture templwt "pdir=\"\$(mktemp -d \"\$wt/p.XXXXXX\")\"" '  team_pass_files a "$pdir" notools' "$GOOD")"
check "a directory made under a path the script did not make fails" fails "$d"
d="$(fixture templlit "pdir=\"\$(mktemp -d /tmp/p.XXXXXX)\"" '  team_pass_files a "$pdir" notools' "$GOOD")"
check "a directory made from an unquoted template fails" fails "$d"
d="$(fixture templok '  base="$(mktemp -d "${TMPDIR:-/tmp}/b.XXXXXX")"' '  pdir="$(mktemp -d "$base/p.XXXXXX")"' '  team_pass_files a "$pdir" notools' "$GOOD")"
check "a directory made under another mktemp directory passes" passes "$d"
d="$(fixture templbase '  base="$wt"' '  pdir="$(mktemp -d "$base/p.XXXXXX")"' '  team_pass_files a "$pdir" notools' "$GOOD")"
check "a directory made under a variable that is not a mktemp directory fails" fails "$d"
d="$(fixture shadow "$MK" 'team_pass_files() { :; }' '  team_pass_files a "$pdir" notools' "$GOOD")"
check "a file that redefines team_pass_files fails" fails "$d"
d="$(fixture otherfn "$MK" 'other() {' '  pdir="$wt"' '}' '  team_pass_files a "$pdir" notools' "$GOOD")"
check "the directory variable assigned in another function fails" fails "$d"
d="$(fixture commented "$MK" '  # team_pass_files a "$pdir" notools' "$GOOD")"
check "a commented-out team_pass_files call fails" fails "$d"
d="$(fixture echoed "$MK" '  echo team_pass_files a "$pdir" notools' "$GOOD")"
check "team_pass_files named as an echo argument fails" fails "$d"
d="$(fixture quoted "$MK" '  echo "team_pass_files a $pdir notools"' "$GOOD")"
check "team_pass_files inside a string fails" fails "$d"
d="$(fixture inheredoc "$MK" '  cat <<EOF' '  team_pass_files a "$pdir" notools' 'EOF' "$GOOD")"
check "team_pass_files inside a heredoc fails" fails "$d"
d="$(fixture after "$MK" "$GOOD" '  team_pass_files a "$pdir" notools')"
check "team_pass_files after the claude call fails" fails "$d"
d="$(fixture infn "$MK" 'prepare() {' '  team_pass_files a "$pdir" notools' '}' 'run() {' "$GOOD" '}')"
check "team_pass_files in another function fails" fails "$d"
d="$(fixture infnok "$MK" 'run() {' '  team_pass_files a "$pdir" notools' "$GOOD" '}')"
check "team_pass_files in the same function passes" passes "$d"
d="$(fixture clobber "$PRE" "  echo '{}' >\"\$pdir/pass-settings.json\"" "$GOOD")"
check "a pass file rewritten between team_pass_files and the claude call fails" fails "$d"
d="$(fixture clobber2 "$PRE" '  cp "$wt/a.json" "$pdir/pass-agents.json"' "$GOOD")"
check "a pass file copied over between team_pass_files and the claude call fails" fails "$d"
d="$(fixture condcall "$MK" '  if team_pass_files a "$pdir" notools; then' "$GOOD" '  fi')"
check "team_pass_files as the condition of an if is a command and passes" passes "$d"
d="$(fixture orcall "$MK" '  true && team_pass_files a "$pdir" notools' "$GOOD")"
check "team_pass_files after && is a command and passes" passes "$d"

echo "-- confined passes"
SM='  S="$(mktemp -d)"'
setw() { printf "  jq -n '{disableAllHooks: %s, permissions: {blockReadsOutsideWorkingDirectories: %s, deny: [\"%s\"]}}' >\"\$S/s.json\"" "$1" "$2" "$3"; }
confsite() { printf '  claude -p --agent security --permission-mode dontAsk --strict-mcp-config --setting-sources "" --settings "$S/s.json" --agents "$S/a.json" %s -- "$p"' "$*"; }
SET="$(setw true true 'Read(~/**)')"
AG='  team_pass_agents security "$S/a.json"'
CONF="$(confsite '--tools "Read,Grep,Glob"')"
SETC="$(printf '  # %s' "${SET#  }")"
AGC="$(printf '  # %s' "${AG#  }")"
conf() {
  local d="$TMP/conf"
  rm -rf "$d"
  mkdir -p "$d"
  printf '%s\n' "$@" >"$d/team-security"
  printf '%s' "$d"
}
d="$(conf "$SM" "$SET" "$AG" "$CONF")"
check "a team-security Read pass with the feat-51 set passes" passes "$d"
d="$(conf "$SM" 'writer() {' "$SET" '}' 'run() {' '  writer' "$AG" "$CONF" '}')"
check "a settings writer in a function the pass's function calls passes" passes "$d"
d="$(conf "$SM" 'writer() {' "$SET" '}' 'run() {' "$AG" "$CONF" '}')"
check "a settings writer in a function nothing calls fails" fails "$d"
d="$(conf "$SM" 'writer() {' "$SET" '}' 'run() {' "$AG" "$CONF" '  writer' '}')"
check "a settings writer called after the claude call fails" fails "$d"
d="$(conf "$SM" "$AG" "$CONF")"
check "a Read pass with no settings writer fails" fails "$d"
d="$(conf "$SM" "$SET" "$CONF")"
check "a Read pass whose agents are not built by team_pass_agents fails" fails "$d"
d="$(conf "$SM" "$(setw false true 'Read(~/**)')" "$AG" "$CONF")"
check "a settings writer with disableAllHooks: false fails" fails "$d"
d="$(conf "$SM" "  jq -n '{disableAllHooks: true, x: {disableAllHooks: false}, permissions: {blockReadsOutsideWorkingDirectories: true, deny: [\"Read(~/**)\"]}}' >\"\$S/s.json\"" "$AG" "$CONF")"
check "a settings writer with a second disableAllHooks key fails" fails "$d"
d="$(conf "$SM" "$(setw true false 'Read(~/**)')" "$AG" "$CONF")"
check "a settings writer without blockReadsOutsideWorkingDirectories: true fails" fails "$d"
d="$(conf "$SM" "$(setw true true 'Read(./x)')" "$AG" "$CONF")"
check "a settings writer without the Read(~/**) deny fails" fails "$d"
d="$(conf "$SM" "$SETC" "  jq -n '{}' >\"\$S/s.json\"" "$AG" "$CONF")"
check "a comment holding the real writer next to a weak writer fails" fails "$d"
d="$(conf "$SM" "$SETC" "$AG" "$CONF")"
check "a comment that holds the only writer fails" fails "$d"
d="$(conf "$SM" "$SET" "  cp \"\$wt/s.json\" \"\$S/s.json\"" "$AG" "$CONF")"
check "a second command that writes the settings path fails" fails "$d"
d="$(conf "$SM" "$SET" "$AGC" "$CONF")"
check "a commented-out team_pass_agents line fails" fails "$d"
d="$(conf "$SM" "$SET" '  team_pass_agents other "$S/a.json"' "$CONF")"
check "a team_pass_agents call for another agent fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" '  cp "$wt/a.json" "$S/a.json"' "$CONF")"
check "a copy over the agents file fails" fails "$d"
d="$(conf "$SM" "$SET" "$CONF" "$AG")"
check "team_pass_agents after the claude call fails" fails "$d"
d="$(conf "$SM" '  S="$wt"' "$SET" "$AG" "$CONF")"
check "a settings directory reassigned to a run-written path fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "$(confsite '--tools "Read,Grep,Glob"' '--settings "$wt/x.json"')")"
check "a second --settings next to the confined one fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "$(confsite '--tools "Read,Grep,Glob,Bash"')")"
check "a Read pass with another tool fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "${CONF/ --strict-mcp-config/}")"
check "a Read pass without --strict-mcp-config fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "$(confsite '--tools "Read,Grep,Glob"' '--setting-sources=user')")"
check "a Read pass with --setting-sources= fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "$(confsite '--tools "Read,Grep,Glob"' '--allowedTools Read')")"
check "a Read pass with --allowedTools fails" fails "$d"
d="$(conf "$SM" "$SET" "$AG" "$CONF")"
mv "$d/team-security" "$d/team-other"
check "a Read pass outside the registered confined files fails" fails "$d"

echo "-- team_run_isolated"
d="$(fixture runner '  team_run_isolated claude -p --agent a -- "$p"')"
check "a call right behind team_run_isolated passes" passes "$d"
d="$(fixture runnerflag '  team_run_isolated claude -p --agent a --allowedTools Read -- "$p"')"
check "a call right behind team_run_isolated passes whatever its flags" passes "$d"
d="$(fixture runnerarg '  claude -p --agent a --allowedTools Read --json-schema team_run_isolated -- "$p"')"
check "team_run_isolated as a flag value does not count" fails "$d"
d="$(fixture runnerecho '  echo team_run_isolated ; claude -p --agent a --allowedTools Read -- "$p"')"
check "team_run_isolated on an earlier command does not count" fails "$d"
d="$(fixture runnerquote '  "team_run_isolated;" claude -p --agent a --allowedTools Read -- "$p"')"
check "team_run_isolated with a glued semicolon does not count" fails "$d"
d="$(fixture runnercomment '  # team_run_isolated' '  claude -p --agent a --allowedTools Read -- "$p"')"
check "team_run_isolated in a comment does not count" fails "$d"

echo "-- exemptions"
d="$(fixture legacy '  claude -p --agent "$ROLE_AGENT" --allowedTools "$tools" -- "$p"')"
mv "$d/x" "$d/team-dispatch"
check "an unconfined site with its exemption passes" passes "$d" "$EXEMPT_ENGINEER_UNTIL_5D"
check "the same site without the exemption fails" fails "$d"
d="$(fixture stale "$PRE" "$GOOD")"
mv "$d/x" "$d/team-librarian"
check "an exemption whose site passes without it is stale" fails "$d" 'team-librarian|a'
check "an exemption with no matching site fails" fails "$d" "$EXEMPT_MECHANIC_UNTIL_7"

echo "-- the real bin/"
check "the registry finds the seven claude call sites of bin/" test "$(site_list "$REPO/bin" | grep -vc OPEN-HEREDOC)" -ge 7
check "every claude call site in bin/ is confined, no-tool or exempt" passes "$REPO/bin" "$EXEMPT_ENGINEER_UNTIL_5D" "$EXEMPT_MECHANIC_UNTIL_7" "$EXEMPT_LIBRARIAN_UNTIL_6"
n="$(registry_check "$REPO/bin" 2>&1 | grep -c '^FAIL' || true)"
check "without the exemptions exactly the engineer, mechanic and librarian sites fail" test "$n" -eq 3
check "the three failures are the engineer, mechanic and librarian sites" test "$(registry_check "$REPO/bin" 2>&1 | grep '^FAIL' | sed 's/^FAIL \(.*\/\)\{0,1\}\(team-[a-z]*\):.*/\2/' | sort | tr '\n' ' ')" = "team-dispatch team-librarian team-mechanic "

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
