## 1. Spec

- [x] 1.1 Add the `session-hooks` delta spec
- [x] 1.2 `openspec validate docs-diagrams-openspec-refresh --strict` is clean before any doc edit

## 2. Diagrams and docs

- [x] 2.1 Draw `session-start` (light and dark), export SVGs, check both renders
- [x] 2.2 Add `docs/diagrams.md` indexing all five diagrams
- [x] 2.3 Link `docs/diagrams.md` from the README and `docs/config.md`; embed the diagram in `docs/hooks.md`
- [x] 2.4 Refresh `CLAUDE.md` (capability count, unspecified list, diagram pointer)

## 3. Ship

- [x] 3.1 Add `changelog.d/docs-7.md`
- [x] 3.2 Run `./tests/run-all.sh`, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`
- [x] 3.3 Archive the change and run `openspec validate --all --strict`
