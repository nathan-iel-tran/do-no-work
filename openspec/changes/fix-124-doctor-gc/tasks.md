## 1. Doctor gc check
Files: `tests/doctor_test.sh`, `bin/dnw-doctor`.
- [x] 1.1 Tests: gc null warns naming gc with the install fix; all timers known gives an ok line naming gc; no gc key is unchanged; a bare JSON null warns for librarian and miner
- [x] 1.2 Count gc in the missing list when the key is present, guard the key test for non-object output, add gc to the ok line

## 2. Docs
- [x] 2.1 `docs/scripts.md` dnw-doctor card, changelog fragment
- [x] 2.2 `openspec validate fix-124-doctor-gc --strict`, doctor suite
