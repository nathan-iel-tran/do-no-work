FILENAME == ARGV[1] {
  if ($4 > 0) { lo[++c] = $3; hi[c] = $3 + $4 - 1 }
  next
}
{
  for (i = 1; i <= c; i++) if ($1 >= lo[i] && $1 <= hi[i]) { print; break }
}
