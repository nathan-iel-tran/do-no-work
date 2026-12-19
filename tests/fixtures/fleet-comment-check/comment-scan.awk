BEGIN {
  in_block = 0
  in_tq = ""
  in_tpl = 0
  hd = ""
  hd_pending = ""
  mlq = ""
  yb = -1
  seen_code = 0
  pydepth = 0
  gob = 0
  prev_code = ""
  nmax = 0
}

FNR == NR { addset[$0 + 0] = 1; next }

{ scan($0, FNR) }

END { finish() }

function setk(n, k, t, d) {
  kind[n] = k
  txt[n] = t
  isdoc[n] = d
  if (n > nmax) nmax = n
}

function blank(s) { return s ~ /^[ \t]*$/ }

function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[ \t]+$/, "", s)
  return s
}

function indent_of(s) {
  match(s, /^[ \t]*/)
  return RLENGTH
}

function blocktext(s) {
  sub(/^[ \t]*\*+[ \t]?/, "", s)
  return s
}

function regex_ok(line, i,    b, pc, w) {
  b = substr(line, 1, i - 1)
  sub(/[ \t]+$/, "", b)
  if (b == "") return 1
  pc = substr(b, length(b), 1)
  if (index("(,=:[!&|?{};", pc) > 0) return 1
  return b ~ /(^|[^A-Za-z0-9_$.])return$/
}

function regex_end(line, i,    j, len, c, cls) {
  len = length(line)
  cls = 0
  for (j = i + 1; j <= len; j++) {
    c = substr(line, j, 1)
    if (c == "\\") { j++; continue }
    if (cls) { if (c == "]") cls = 0; continue }
    if (c == "[") { cls = 1; continue }
    if (c == "/") return j
  }
  return 0
}

function pydoc_ok() {
  if (!seen_code) return 1
  if (prev_code ~ /:[ \t]*$/) return 1
  if (prev_code ~ /^[ \t]*[A-Za-z_][A-Za-z0-9_.]*[ \t]*(:[^=]*)?=/) return 1
  if (prev_code == "docstring") return 0
  return 0
}

function note_code(n, s) {
  if (lang == "go") {
    if (gob && s ~ /^[)}]/) gob = 0
    else if (!gob && s ~ /^(type|const|var)[ \t].*(\(|\{)[ \t]*$/) { goblk[n] = 0; gob = 1 }
    if (!(n in goblk)) goblk[n] = gob
  }
  seen_code = 1
  prev_code = s
  if (lang == "yml" && s ~ /(^|[ \t:-])[|>][-+0-9]*[ \t]*$/) {
    match(s, /^[ \t]*(-[ \t]+)*/)
    yb = RLENGTH
  }
}

function scan(line, n,    jj, i, len, c, c2, c3, q, code, cs, mk, p, rest, hasc, tcmt, isd, tri, after, standalone, j, w, dash, prevc, ok, pre) {
  sub(/\r$/, "", line)
  rawl[n] = line
  if (n > nmax) nmax = n

  if (hd != "") {
    w = line
    if (hd_dash) sub(/^\t+/, "", w)
    if (w == hd) hd = ""
    setk(n, "S", "", 0)
    return
  }
  if (yb >= 0) {
    if (blank(line) || indent_of(line) > yb) { setk(n, "S", "", 0); return }
    yb = -1
  }
  if (in_block) {
    p = index(line, "*/")
    if (p == 0) { setk(n, "F", blocktext(line), blockdoc); return }
    in_block = 0
    if (blank(substr(line, p + 2))) { setk(n, "F", blocktext(substr(line, 1, p - 1)), blockdoc); return }
    setk(n, "C", "", 0)
    note_code(n, line)
    return
  }
  if (in_tq != "") {
    p = index(line, in_tq)
    if (p == 0) { setk(n, tq_kind, line, tq_doc); return }
    in_tq = ""
    if (tq_kind == "F" && !blank(substr(line, p + 3))) {
      for (j = tq_start; j <= n; j++) setk(j, "C", "", 0)
      prev_code = line
      return
    }
    setk(n, tq_kind, substr(line, 1, p - 1), tq_doc)
    return
  }

  i = 1
  code = 0
  q = ""
  if (lang == "sh" && mlq != "") { q = mlq; code = 1 }
  if (in_tpl) {
    p = index(line, "`")
    if (p == 0) { setk(n, "C", "", 0); return }
    in_tpl = 0
    i = p + 1
    code = 1
  } else if (q == "" && blank(line)) {
    setk(n, "B", "", 0)
    return
  }

  len = length(line)
  cs = 0
  mk = 0
  hasc = 0
  tcmt = ""
  while (i <= len) {
    c = substr(line, i, 1)
    c2 = substr(line, i, 2)
    prevc = (i > 1) ? substr(line, i - 1, 1) : ""
    if (q != "") {
      if (c == "\\" && !(q == "'" && (lang == "sh" || lang == "yml" || lang == "sql" || lang == "rs"))) { i += 2; continue }
      if (c == q) q = ""
      i++
      continue
    }
    if (c == " " || c == "\t") { i++; continue }

    if (lang == "py") {
      if (c == "#") { cs = i; mk = 1; break }
      if (c == "\"" || c == "'") {
        tri = c c c
        if (substr(line, i, 3) == tri) {
          standalone = (code == 0) && pydepth == 0 && !(seen_code && prev_code ~ /[(\[{,=\\][ \t]*$/)
          rest = substr(line, i + 3)
          p = index(rest, tri)
          if (p > 0) {
            after = substr(rest, p + 3)
            if (standalone && blank(after)) {
              ok = pydoc_ok()
              setk(n, "F", substr(rest, 1, p - 1), ok)
              seen_code = 1
              prev_code = "docstring"
              return
            }
            code = 1
            i = i + 3 + p + 2
            continue
          }
          in_tq = tri
          tq_start = n
          if (standalone) {
            tq_kind = "F"
            tq_doc = pydoc_ok()
            setk(n, "F", rest, tq_doc)
            seen_code = 1
            prev_code = "docstring"
          } else {
            tq_kind = "S"
            tq_doc = 0
            setk(n, "C", "", 0)
            note_code(n, line)
          }
          return
        }
        q = c
        code = 1
        i++
        continue
      }
      if (c == "(" || c == "[" || c == "{") pydepth++
      if ((c == ")" || c == "]" || c == "}") && pydepth > 0) pydepth--
    } else if (lang == "sh" || lang == "yml") {
      if (c == "#" && (i == 1 || prevc == " " || prevc == "\t" || (lang == "sh" && (prevc == ";" || prevc == "(" || prevc == "|" || prevc == "&")))) { cs = i; mk = 1; break }
      if (lang == "sh" && c == "\\") { i += 2; code = 1; continue }
      if (c == "\"" || c == "'") {
        if (lang == "sh" || i == 1 || index(" \t:[,{-", prevc) > 0) { q = c }
        code = 1
        i++
        continue
      }
      if (lang == "sh" && c2 == "<<" && substr(line, i + 2, 1) != "<" && prevc != "<" && !(index(substr(line, 1, i - 1), "((") > 0 && index(substr(line, i), "))") > 0)) {
        j = i + 2
        dash = 0
        if (substr(line, j, 1) == "-") { dash = 1; j++ }
        while (substr(line, j, 1) == " " || substr(line, j, 1) == "\t") j++
        if (substr(line, j, 1) == "'" || substr(line, j, 1) == "\"" || substr(line, j, 1) == "\\") j++
        w = ""
        while (substr(line, j, 1) ~ /[A-Za-z0-9_]/) { w = w substr(line, j, 1); j++ }
        if (substr(line, j, 1) == "'" || substr(line, j, 1) == "\"") j++
        if (w ~ /^[A-Za-z_]/) { hd_pending = w; hd_dash_pending = dash }
        code = 1
        i = j
        continue
      }
    } else {
      if (c == "/" && c2 == "//" && lang != "css" && lang != "sql" && prevc != ":") { cs = i; mk = 2; break }
      if (lang == "sql" && c2 == "--") { cs = i; mk = 2; break }
      if (c2 == "/*") {
        c3 = substr(line, i, 3)
        isd = (lang != "css" && lang != "sql" && c3 == "/**" && substr(line, i, 4) != "/**/" && substr(line, i, 4) != "/***") ? 1 : 0
        rest = substr(line, i + 2)
        p = index(rest, "*/")
        if (p > 0) {
          after = substr(rest, p + 2)
          if (code == 0 && blank(after)) {
            w = substr(rest, 1, p - 1)
            sub(/^[*!]+/, "", w)
            setk(n, "F", w, isd)
            return
          }
          w = substr(rest, 1, p - 1)
          sub(/^[*!]+/, "", w)
          tcmt = tcmt " " w
          hasc = 1
          i = i + 2 + p + 1
          continue
        }
        in_block = 1
        blockdoc = isd
        w = rest
        sub(/^[*!]+/, "", w)
        if (code == 0) { setk(n, "F", w, isd); return }
        setk(n, "T", w, 0)
        note_code(n, substr(line, 1, i - 1))
        return
      }
      if (c == "/" && lang == "ts" && regex_ok(line, i)) {
        p = regex_end(line, i)
        if (p > 0) { code = 1; i = p + 1; continue }
      }
      if (c == "\\") { i += 2; code = 1; continue }
      if (c == "`" && (lang == "ts" || lang == "go")) {
        rest = substr(line, i + 1)
        p = index(rest, "`")
        code = 1
        if (p == 0) { in_tpl = 1; setk(n, "C", "", 0); note_code(n, line); return }
        i = i + 1 + p + 1
        continue
      }
      if (c == "'" && lang == "rs") {
        code = 1
        if (substr(line, i + 2, 1) == "'") { i += 3; continue }
        if (substr(line, i + 1, 1) == "\\") {
          p = index(substr(line, i + 2), "'")
          if (p > 0) { i += 2 + p; continue }
        }
        i++
        continue
      }
      if (c == "\"" || c == "'") { q = c; code = 1; i++; continue }
    }
    code = 1
    i++
  }

  if (lang == "sh") {
    mlq = q
    if (hd_pending != "") { hd = hd_pending; hd_dash = hd_dash_pending; hd_pending = "" }
  }

  if (cs > 0) {
    w = substr(line, cs + mk)
    isd = 0
    if (lang == "rs" && (substr(line, cs, 3) == "///" && substr(line, cs, 4) != "////" || substr(line, cs, 3) == "//!")) { isd = 1; sub(/^[\/!]/, "", w) }
    if (code) {
      setk(n, "T", tcmt " " w, 0)
      note_code(n, substr(line, 1, cs - 1))
    } else {
      setk(n, "F", w, isd)
    }
    return
  }
  if (hasc) {
    setk(n, "T", tcmt, 0)
    note_code(n, line)
    return
  }
  setk(n, "C", "", 0)
  note_code(n, line)
}

function has_license(t) {
  return t ~ /Copyright|SPDX-License-Identifier|Licensed under/
}

function has_generated(t) {
  return t ~ /Code generated|DO NOT EDIT|@generated/
}

function has_url(t) {
  return t ~ /https?:\/\//
}

function has_ticket(t,    u, k) {
  u = t
  while (match(u, /(^|[^A-Za-z0-9])[A-Z][A-Z0-9]+-[0-9]+([^A-Za-z0-9]|$)/)) {
    k = substr(u, RSTART, RLENGTH)
    sub(/^[^A-Z]*/, "", k)
    sub(/-.*/, "", k)
    if (k !~ /^(UTF|SHA|ISO|RFC|MD|AES|RSA|TLS|SSL|HTTP|HS|RS|ES|EC|PEM|UUID|CVE|X)$/) return 1
    u = substr(u, RSTART + RLENGTH - 1)
  }
  return t ~ /(^|[^A-Za-z0-9&])#[0-9]+([^A-Za-z0-9]|$)/
}

function has_todo(t) {
  return t ~ /(^|[^A-Za-z0-9_])(TODO|FIXME|XXX|HACK)([^A-Za-z0-9_]|$)/
}

function reason_after(t, re,    u) {
  u = t
  if (!match(u, re)) return 0
  u = substr(u, RSTART + RLENGTH)
  return u ~ /[A-Za-z0-9]/
}

function supp(t) {
  if (t ~ /^[ \t]*(eslint-disable|stylelint-disable)/) return (t ~ /(^|[ \t])--[ \t]+[^ \t-]/) ? 1 : 2
  if (t ~ /^[ \t]*(eslint-enable|eslint-env|stylelint-enable)/) return 1
  if (t ~ /^[ \t]*@ts-(expect-error|ignore|nocheck)/) return reason_after(t, "@ts-(expect-error|ignore|nocheck)") ? 1 : 2
  if (t ~ /^[ \t]*(ruff: )?noqa/) return reason_after(t, "noqa(:[ \t]*[A-Za-z]+[0-9]+([, \t]+[A-Z]+[0-9]+)*)?") ? 1 : 2
  if (t ~ /^[ \t]*type:[ \t]*ignore/) return reason_after(t, "type:[ \t]*ignore(\\[[^]]*\\])?") ? 1 : 2
  if (t ~ /^[ \t]*pyright:[ \t]*ignore/) return reason_after(t, "pyright:[ \t]*ignore(\\[[^]]*\\])?") ? 1 : 2
  if (t ~ /^[ \t]*pylint:[ \t]*disable/) return reason_after(t, "pylint:[ \t]*disable=[A-Za-z0-9,_-]+") ? 1 : 2
  if (t ~ /^[ \t]*nolint/) return reason_after(t, "nolint(:[A-Za-z0-9,_-]+)?") ? 1 : 2
  if (t ~ /^[ \t]*#?nosec/) return reason_after(t, "nosec([ \t]+G[0-9]+)?") ? 1 : 2
  if (t ~ /^[ \t]*shellcheck[ \t]+disable=/) return reason_after(t, "shellcheck[ \t]+disable=SC[0-9]+(,SC[0-9]+)*") ? 1 : 2
  if (t ~ /^[ \t]*biome-ignore/) return (t ~ /biome-ignore[^:]*:[ \t]*[^ \t]/) ? 1 : 2
  return 0
}

function directive(t) {
  if (t ~ /^[ \t]*(go:|\+build|line )/) return 1
  if (t ~ /^[ \t]*shellcheck[ \t]+(source|shell|enable|external-sources)/) return 1
  if (t ~ /^[ \t]*((istanbul|c8|v8)[ \t]+ignore|prettier-ignore|@vitest-environment|@jest-environment|@license|sourceMappingURL=|yaml-language-server|yamllint|-\*- coding|lint:ignore|fmt:[ \t]*(off|on|skip)|isort:|nosemgrep|NOLINT)/) return 1
  if (t ~ /^[ \t]*\/[ \t]*<reference/) return 1
  if (t ~ /^[ \t]*(\+goose|\+migrate|migrate:(up|down)|name:[ \t]+[A-Za-z0-9_]+[ \t]+:[a-z]+)/) return 1
  return 0
}

function classify(t) {
  if (has_todo(t)) return "TODO without a ticket id (e.g. ABC-123)"
  if (t ~ /^[ \t]*(---|===|###|\*\*\*|~~~|___|\/\/\/)|──|══|━━/) return "banner comment"
  if (t ~ /[;{}][ \t]*$/ || t ~ /^[ \t]*(if|for|while|switch)[ \t]*\(/ || t ~ /^[ \t]*(const|let|var)[ \t]+[A-Za-z_$][A-Za-z0-9_$]*[ \t]*[=:]/ || t ~ /^[ \t]*(def|func|function)[ \t]+[A-Za-z_]/ || t ~ /^[ \t]*(import|from)[ \t]+[A-Za-z_.\/"'@-]+[ \t]*(import|from|$)/ || t ~ /^[ \t]*[A-Za-z_.]+\(.*\)[ \t;]*$/) return "commented-out code"
  return "comment not allowed: no comments by default; rename, extract or type the code, or link the external constraint"
}

function run_text(s, e,    m, r) {
  r = ""
  for (m = s; m <= e; m++) r = r "\n" txt[m]
  return r
}

function go_doc_ok(e,    nl) {
  if (lang != "go" || e + 1 > nmax || kind[e + 1] != "C") return 0
  nl = rawl[e + 1]
  if (nl ~ /^(func|type|var|const)[ \t]+(\([^)]*\)[ \t]*)?[A-Z]/) return 1
  if (goblk[e + 1] && nl ~ /^[ \t]+[A-Z][A-Za-z0-9_]*([ \t]+[A-Za-z*\[(]|[ \t]*=|[ \t]*,|[ \t]*$|\()/) return 1
  return nl ~ /^package[ \t]/
}

function decl_ok(e,    nl) {
  if (e + 1 > nmax || kind[e + 1] != "C") return 0
  nl = rawl[e + 1]
  if (lang == "rs") return nl ~ /^[ \t]*(pub|fn|struct|enum|trait|impl|mod|const|static|type|use|macro_rules|async|unsafe|extern|#\[)/ || nl ~ /^[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*[:,]/ || nl ~ /^[ \t]+[A-Z][A-Za-z0-9_]*[ \t]*[({,]/
  if (nl ~ /^[ \t]*(export|declare|abstract|async|function|class|interface|type|enum|const|let|var|public|private|protected|static|readonly|get|set|constructor|namespace|module|@)([^A-Za-z0-9_$]|$)/) return 1
  if (nl ~ /^[ \t]*[A-Za-z_$][A-Za-z0-9_$]*\??[ \t]*:/) return 1
  if (nl ~ /^[ \t]*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*(<[^>]*>)?\(/ && (nl !~ /;[ \t]*$/ || nl ~ /\)[ \t]*:/)) return 1
  return 0
}

function judge_run(n,    s, e, rt, t) {
  s = rs[n]
  e = re[n]
  t = txt[n]
  rt = run_text(s, e)
  if (n == 1 && (lang == "sh" || lang == "py") && rawl[1] ~ /^#!/) return ""
  if (isdoc[n]) {
    if (lang == "rs" && rawl[n] ~ /\/\/!/) return ""
    if (lang == "py" || decl_ok(e)) return ""
    return "doc comment is not attached to a declaration"
  }
  if (has_generated(rt)) return ""
  if (has_license(rt) && s <= 40) return ""
  if (has_todo(t)) {
    if (has_ticket(t) || has_url(t)) return ""
    return classify(t)
  }
  if (has_url(t)) return ""
  if (e - s < 3 && has_url(rt)) return ""
  if (go_doc_ok(e)) return ""
  return classify(t)
}

function judge_trailing(n,    t) {
  t = txt[n]
  if (has_todo(t)) return (has_ticket(t) || has_url(t)) ? "" : classify(t)
  if (has_url(t)) return ""
  if (lang == "yml" && t ~ /^[ \t]*(tag=)?v?[0-9][0-9A-Za-z.+-]*[ \t]*$/) return ""
  if (lang == "go" && goblk[n] && rawl[n] ~ /^[ \t]+[A-Z][A-Za-z0-9_]*[ \t]+[A-Za-z*\[]/) return ""
  return classify(t)
}

function judge(n,    t, sv) {
  t = txt[n]
  if (trim(t) == "" && kind[n] == "F") return ""
  if (kind[n] == "F" && n == 1 && rawl[1] ~ /^#!/) return ""
  sv = supp(t)
  if (sv == 1) return ""
  if (sv == 2) return "lint suppression needs a reason (e.g. -- why, or text after the code)"
  if (directive(t)) return ""
  if (kind[n] == "T") return judge_trailing(n)
  return judge_run(n)
}

function finish(    n, m, e, v) {
  for (n = 1; n <= nmax; n++) {
    if (kind[n] == "F" && (n == 1 || kind[n - 1] != "F")) {
      e = n
      while (e + 1 <= nmax && kind[e + 1] == "F") e++
      for (m = n; m <= e; m++) { rs[m] = n; re[m] = e }
    }
  }
  for (n = 1; n <= nmax; n++) {
    if (!(n in addset)) continue
    if (kind[n] != "F" && kind[n] != "T") continue
    v = judge(n)
    if (v != "") printf "::error file=%s,line=%d::%s\n", file, n, v
  }
}
