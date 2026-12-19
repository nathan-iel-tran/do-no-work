## ADDED Requirements

### Requirement: No producer pipes into early-exit readers
Scripts and hooks that run under `set -o pipefail` SHALL NOT pipe a producer into a reader that can stop before end of input (`awk` with `exit`, `grep -q`, `head`). They SHALL feed such a reader from a here-string or file, or use a reader that consumes all its input, so a large input never ends the producer with SIGPIPE. `review-eval reviewer` SHALL load a claude-review workflow larger than a pipe buffer.

#### Scenario: Workflow larger than a pipe buffer
- **WHEN** `review-eval reviewer file:<workflow>` reads a workflow of more than 256 KiB whose keys sit at the top
- **THEN** it prints the reviewer snapshot and exits 0, with no `Broken pipe` error
