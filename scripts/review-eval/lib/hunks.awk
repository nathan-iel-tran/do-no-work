/^@@ -[0-9]/ {
  split($2, o, ",")
  split($3, n, ",")
  oc = (o[2] == "" ? 1 : o[2])
  nc = (n[2] == "" ? 1 : n[2])
  print substr(o[1], 2), oc, substr(n[1], 2), nc
}
