team-dispatch tests split into five parallel suites sharing one fixture and a copied seed remote, so the slowest suite no longer sets the CI critical path (about 90s serial down to about 20s)
