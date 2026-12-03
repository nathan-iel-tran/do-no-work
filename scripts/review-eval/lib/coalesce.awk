{
  l = $1 + 0
  ap = ($2 == "approx")
  if (s == "") { s = l; e = l; a = ap; next }
  if (l - e <= gap + 1) {
    if (l > e) e = l
    if (ap) a = 1
    next
  }
  print s, e, (a ? "approx" : "exact")
  s = l; e = l; a = ap
}
END { if (s != "") print s, e, (a ? "approx" : "exact") }
