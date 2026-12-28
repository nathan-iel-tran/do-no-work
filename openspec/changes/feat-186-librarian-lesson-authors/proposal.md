## Why
The librarian takes lessons only from PRs whose author is in `label_actors`. The engineer GitHub App opens the engineer PRs, and `gh search prs` reports its login as `<slug>[bot]`, so its lessons are dropped unless the bot is added to `label_actors`, and that list also decides who may apply `ready`, `role:*` and answer questions. Adding the bot there to get its lessons would hand it gating authority.

## What Changes
- New optional config key `lesson_authors`: logins whose merged PRs the librarian learns from, in addition to `label_actors`. When unset, the librarian derives `<slug>[bot]` from the configured engineer App (`eng_app_id_command`, `eng_app_key_command`, one `GET /app`). When the App is not configured or the lookup fails, the librarian logs why and collects from `label_actors` alone, as before.
- `lesson_authors` is validated like `label_actors` (a non-empty array of names without whitespace); a malformed value exits 2 with the config error before any collection.
- `label_actors` checks are untouched: `lesson_authors` and the derived bot grant no label, role or answer authority.
- Docs: `docs/config.md`, `docs/team.md`, `docs/scripts.md`, `examples/team/config.json`.

## Impact
Modified spec `software-team`: Nightly librarian. Touches `bin/team-lib.sh` (a config check, a default and one slug lookup helper) and `bin/team-librarian`. No guard hook, deny rule or dispatch path changes.
