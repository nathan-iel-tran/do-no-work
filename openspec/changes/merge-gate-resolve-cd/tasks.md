## 1. Merge gate resolves the repo

- [x] 1.1 Failing tests first: cd target resolves the repo, session cwd resolves the repo, explicit -R wins, two cds ask, non-repo cd asks
- [x] 1.2 `gate-self-merge.sh`: resolve repo from -R, a single leading cd, or cwd; pass -R to every gh call
- [x] 1.3 `docs/hooks.md` table and changelog fragment
- [x] 1.4 `./tests/run-all.sh` and `openspec validate --all --strict`
