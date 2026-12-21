## 1. Tests first

- [x] 1.1 Behaviour tests in `tests/team_security_test.sh`: non-empty directory, empty directory, symlink (to a file and to a directory) and FIFO named `.semgrepignore` / `.gitleaksignore`, at root and nested; the audit completes, scanners run, findings are reported, the record has a `notes` entry per case
- [x] 1.3 Review fixes: name collision, renamed contents scanned and reported, original path in findings, newline in a path
- [x] 1.4 Review round 2: shared `free_name` (numbered, bounded name) for the ignore-directory rename and `quarantine_config`; 237 colliding siblings; nested rename mapped back in order
- [x] 1.2 Confirm they fail on origin/main

## 2. Code

- [x] 2.1 `bin/team-security`: `neutralise_ignore_entry`, `repo_note`, `notes` in the run record

## 3. Docs

- [x] 3.1 `docs/team.md`
- [x] 3.2 changelog.d/fix-49.md, TODO follow-ups
- [x] 3.3 `openspec validate fix-49-semgrepignore-dir --strict`
