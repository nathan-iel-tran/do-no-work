## Default timeout
`CI_WAIT_TIMEOUT` stays 1200. Background runs have no 10-minute cap and CI on this repo can exceed 570 s, so lowering the default would make background waits time out early. The bug was that nothing told foreground callers to override it; the help now does, and the skill briefs say `CI_WAIT_TIMEOUT=570`.
