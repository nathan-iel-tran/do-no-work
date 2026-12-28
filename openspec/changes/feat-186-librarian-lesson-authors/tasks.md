## 1. Tests first
- [x] 1.1 `tests/team_librarian_test.sh`: derived `<slug>[bot]` accepted without being in `label_actors`; explicit `lesson_authors` honoured and replaces the derivation; an author in neither list rejected; `lesson_authors` grants no `label_actors` authority; malformed `lesson_authors` exits 2

## 2. Code
- [x] 2.1 `bin/team-lib.sh`: `lesson_authors` default (null) and check; `team_app_slug`
- [x] 2.2 `bin/team-librarian`: author allowlist is `label_actors` plus `lesson_authors` (or the derived App login)

## 3. Docs and records
- [x] 3.1 `docs/config.md`, `docs/team.md`, `docs/scripts.md`, `examples/team/config.json`
- [x] 3.2 Changelog fragment `changelog.d/feat-186.md`
- [x] 3.3 `openspec validate feat-186-librarian-lesson-authors --strict`
