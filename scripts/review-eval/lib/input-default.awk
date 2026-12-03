$0 ~ ("^ +" name ": *$") && !found {
  match($0, /^ */)
  ind = RLENGTH
  found = 1
  next
}
found {
  if ($0 ~ /^[ \t]*$/) next
  match($0, /^ */)
  if (RLENGTH <= ind) exit
  if ($0 ~ /^ +default:/) {
    v = $0
    sub(/^ +default: */, "", v)
    gsub(/^['"]|['"]$/, "", v)
    print v
    exit
  }
}
