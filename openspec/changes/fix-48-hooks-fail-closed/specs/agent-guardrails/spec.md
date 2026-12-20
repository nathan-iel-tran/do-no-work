## ADDED Requirements

### Requirement: Guard hooks work without a temp disk
`autonomy-gate`, `openspec-autonomy`, `team-chief-write-guard`, `worktree-guard` and `protect-lint-config` SHALL read and parse the hook input without a here-string, so an unwritable temp directory or a full disk does not change their answer. `autonomy-gate` SHALL answer `deny` when its python gate exits non-zero. `protect-lint-config` SHALL answer `ask` when it cannot parse the hook input or the edit text. No guard SHALL exit 1, which Claude Code treats as non-blocking.

#### Scenario: Large command with no temp disk
- **WHEN** a Bash command over 64 KiB runs `git push origin main` and `TMPDIR` is unwritable with a small file-size limit
- **THEN** `autonomy-gate` answers `deny` as it does with a writable temp dir

#### Scenario: OpenSpec auto-approval with no temp disk
- **WHEN** a command over 64 KiB is a single allowed `git commit` in an OpenSpec repo, or has a disallowed segment, and no temp file can be written
- **THEN** `openspec-autonomy` answers `allow` for the first and makes no decision for the second

#### Scenario: Chief write with no temp disk
- **WHEN** a chief agent writes outside the write paths with content over 64 KiB and no temp file can be written
- **THEN** `team-chief-write-guard` answers `deny`

#### Scenario: Unreadable edit text
- **WHEN** `protect-lint-config` gets a `tsconfig.json` edit whose `edits` entries are not objects, or input that is not JSON
- **THEN** the answer is `ask`
