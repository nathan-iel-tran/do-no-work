## Why

fix-49 (#106): `clone_repo` in `bin/team-security` deletes repo-planted scanner ignore files with `find ... -delete`. A non-empty directory named `.semgrepignore` or `.gitleaksignore` makes the delete fail, `clone_repo` returns 1 and the repo gets no scanner or model pass; a directory that does get deleted (empty), a symlink or a FIFO is dropped without a trace. The audited repo is untrusted input and must not be able to abort, redirect or silence its own audit.

Semgrep documents no flag to disable `.semgrepignore` loading or to point at another ignore file (https://docs.semgrep.dev/ignoring-files-folders-code lists only `--exclude`, `--include`, `--no-git-ignore`), and semgrep is not installed where this was built, so a flag cannot be verified. The path is neutralised before the scanners run instead.

## What Changes

- Every entry named `.gitleaksignore` or `.semgrepignore` outside `.git` is neutralised by kind: a regular file or symlink is removed (the link, never its target); a directory is renamed to `<name>.dir` (`<name>.dir.1`, `<name>.dir.2` and so on when the name is taken, so the name stays short whatever the repo holds) so its contents are still scanned, and findings under the renamed path are reported under the repo's original path; any other type (FIFO, socket, device) is removed.
- Each neutralised entry is recorded as a `notes` entry in the run record and logged: `<repo>: <path> was a <kind>, <action>`, one JSON string per note with control characters in paths shown as `?`, so a path cannot forge another note. Only a real `mv` or `rm` failure is an error for that repo.

## Impact

- Spec: software-team (security auditor).
- Docs: `docs/team.md`.
