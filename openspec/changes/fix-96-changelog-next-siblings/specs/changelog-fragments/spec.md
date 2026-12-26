## MODIFIED Requirements

### Requirement: Next free ID
`scripts/changelog.sh next <type>` SHALL print `<type>-<max+1>`, where `max` is the highest number used for that type in any of: an `<type>-<N>` ID anywhere in `CHANGELOG.md`; a fragment name in `changelog.d/` of the current checkout; a fragment name in `changelog.d/` of any other worktree of the same git repository, committed or not, skipping worktree paths that no longer exist; or an ID at the start of a local branch name or an `origin` remote-tracking branch name (after stripping `origin/`), where the name matches `<type>-<N>` followed by the end of the name or `-`. It SHALL print `<type>-1` when none is used. It SHALL make no network call and SHALL NOT fetch. Outside a git repository, or in a repository with no other worktrees and no matching branches, it SHALL read only `CHANGELOG.md` and the local fragments. A git command that fails inside a repository SHALL fail `next`. A type other than `feat`, `fix`, `docs` or `chore` SHALL print `unknown type: <type>` to stderr and exit 2.

#### Scenario: IDs from both sources
- **WHEN** `CHANGELOG.md` lists `feat-2` and `fix-7`, and fragments `feat-5` and `docs-1` exist
- **THEN** `next feat` prints `feat-6`, `next fix` prints `fix-8`, `next docs` prints `docs-2` and `next chore` prints `chore-1`

#### Scenario: Fragment in a sibling worktree
- **WHEN** another worktree of the repository holds an uncommitted `changelog.d/fix-5.md`
- **THEN** `next fix` in this worktree prints `fix-6`

#### Scenario: Branch name reserves an ID
- **WHEN** a local branch `fix-9-something` or a remote-tracking branch `origin/chore-12-x` exists and no fragment carries that ID
- **THEN** `next fix` prints `fix-10` and `next chore` prints `chore-13`

#### Scenario: Branch names that reserve nothing
- **WHEN** the only branches are `fix-9x`, `prefix-fix-9` and `hotfix-9-a`, or `feat-40-x` while asking for `fix`
- **THEN** `next fix` is unaffected by them

#### Scenario: Not a git repository
- **WHEN** the current directory is not inside a git repository
- **THEN** `next` reads `CHANGELOG.md` and `changelog.d/` of the current directory only

#### Scenario: Unknown type
- **WHEN** the user runs `scripts/changelog.sh next bogus`
- **THEN** it exits 2 with `unknown type: bogus`
