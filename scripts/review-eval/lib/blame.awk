length($1) == 40 && $1 ~ /^[0-9a-f]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ {
  sha = $1
  orig = $2
  final = $3
  next
}
/^filename / {
  fname = substr($0, 10)
  next
}
/^\t/ {
  printf "%s\t%s\t%s\t%s\t%s\t%s\n", path, kind, final, sha, orig, fname
}
