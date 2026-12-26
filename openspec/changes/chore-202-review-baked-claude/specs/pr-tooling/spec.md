## ADDED Requirements

### Requirement: Baked Claude Code for review steps
Before each Claude step, `claude-review.yml` SHALL run `scripts/claude-review-baked-claude.sh` from the trusted `tools-ref` and pass its `path` output as `path_to_claude_code_executable`. The script SHALL output a path only when the runner is linux-x64, the binary `<BAKED_ROOT>/<version>/claude` exists for the exact version the pinned claude-code-action installs (read from that action's `src/entrypoints/run.ts`), and its sha256 equals the `linux-x64` checksum in that version's release manifest. In every other case it SHALL output an empty path so the action installs Claude Code itself, except a checksum mismatch, which SHALL fail the step.

#### Scenario: Matching baked build
- **WHEN** the action pins version 2.1.332 and `/opt/claude-code/2.1.332/claude` matches the manifest checksum
- **THEN** the step outputs that path and the action skips its install

#### Scenario: Action pins a newer version
- **WHEN** the action pins a version the runner has no baked build for
- **THEN** the step outputs an empty path and the action installs that version

#### Scenario: Changed baked binary
- **WHEN** the baked binary's sha256 differs from the manifest checksum
- **THEN** the step exits 1 with an error naming both checksums

#### Scenario: Manifest unreachable
- **WHEN** the release manifest cannot be fetched
- **THEN** the step outputs an empty path
