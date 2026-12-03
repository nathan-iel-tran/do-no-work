{ os[NR] = $1; oc[NR] = $2; ns[NR] = $3; nc[NR] = $4; n = NR }
END {
  m = split(q, ql, " ")
  for (i = 1; i <= m; i++) {
    l = ql[i]
    shift = 0
    status = "exact"
    lo = -1
    hi = -1
    for (h = 1; h <= n; h++) {
      if (nc[h] > 0) {
        start = ns[h]
        end = ns[h] + nc[h] - 1
      } else {
        start = ns[h] + 1
        end = ns[h]
      }
      if (nc[h] > 0 && l >= start && l <= end) {
        if (oc[h] > 0) {
          status = "approx"
          lo = os[h]
          hi = os[h] + oc[h] - 1
        } else {
          status = "none"
        }
        break
      }
      if (end < l) shift += oc[h] - nc[h]
    }
    if (status == "exact") {
      lo = l + shift
      hi = lo
    }
    print l, lo, hi, status
  }
}
