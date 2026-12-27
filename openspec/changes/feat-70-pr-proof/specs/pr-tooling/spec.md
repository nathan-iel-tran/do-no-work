## ADDED Requirements

### Requirement: Machine-made PR Proof
`bin/pr-proof [-C DIR] -- CMD...` SHALL run `CMD` in `DIR` (default `.`) with stdout and stderr captured, and `bin/pr-proof [-C DIR] --file FILE` SHALL read a saved output file instead. It SHALL strip ANSI escapes and carriage returns, then extract the counts from the output with this precedence: the result rows (`pass`, `FAIL`, `covered`, `skip`) of a `tests/run-all.sh` table, counting `pass` and `covered` as ok and ignoring `skip`; else the final pytest summary (`N passed`, `N failed`, `N error`) or jest `Tests:` line; else the `node --test` totals, the `ℹ pass N` and `ℹ fail N` lines (or `# pass N` and `# fail N` in TAP output), summed across every block in the output; else `Results: N passed, M failed` lines, summed; else the lines that begin with `ok` or `FAIL` followed by whitespace. It SHALL print, on stdout, a summary line `N ok, M FAIL, exit E, head SHA` (`exit E` only when it ran a command; `head` is `git rev-parse --short=12 HEAD` in `DIR` or the `--sha` value, followed by `(dirty tree)` when `git status --porcelain` is not empty), a blank line, then `<details>` with `<summary>Full output</summary>` holding a code fence (longer than any backtick run in the output) of the command line, the output, and a footer `pr-proof: ` plus the summary line. Output over 40000 bytes SHALL keep its first 100 and last 400 lines with a line saying how many lines were elided, and any output still over 40000 bytes after that cut, or that has 500 lines or fewer, SHALL keep its first 10000 and last 30000 bytes with a line saying how many bytes were elided. A `run-all.sh` table with no `pass`, `covered` or `FAIL` row SHALL give no counts. A final line with no newline SHALL still leave the footer on its own line. It SHALL exit with the command's status (non-zero when `M` is above 0), 2 when no counts are found, when `DIR` has no head and no `--sha` is given, or for bad arguments, and in that case print no block on stdout; when it ran a command and found no counts it SHALL print the command's exit code and the last 40 lines of its output on stderr.

#### Scenario: Suite lines
- **WHEN** the command prints 3 `ok` lines and 1 `FAIL` line and exits 1
- **THEN** the summary line is `3 ok, 1 FAIL, exit 1, head <sha>` and `pr-proof` exits 1

#### Scenario: Runner summaries
- **WHEN** the output ends with `5 passed, 1 failed in 0.2s`, or a jest `Tests:  1 failed, 5 passed, 6 total`, or a `run-all.sh` table of 3 `pass` and 1 `FAIL` rows
- **THEN** the counts are 5 and 1, 5 and 1, and 3 and 1

#### Scenario: node test totals
- **WHEN** the output holds two `node --test` blocks, `ℹ pass 21` and `ℹ fail 0` then `ℹ pass 3` and `ℹ fail 1` (or the same as `# pass` and `# fail` lines), plus `ok` lines
- **THEN** the counts are 24 and 1, and the `ok` lines are ignored

#### Scenario: Results lines
- **WHEN** the output holds `Results: 5 passed, 1 failed` and `Results: 2 passed, 0 failed` and no run-all table, pytest, jest or node totals
- **THEN** the counts are 7 and 1, and any `ok` lines are ignored

#### Scenario: Counts are in the pasted output
- **WHEN** a block is printed
- **THEN** the summary line also appears as the footer inside the fenced output

#### Scenario: No counts
- **WHEN** the output has no recognisable counts
- **THEN** `pr-proof` prints no block and exits 2
