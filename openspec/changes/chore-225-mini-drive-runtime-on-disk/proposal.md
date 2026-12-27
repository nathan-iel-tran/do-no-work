## Why

The self-hosted Mini shards restored a ~99 MB drive runtime tarball from the Actions cache every job: 9-15 s per shard over 10 runs, then the build step found the runtime ready in under 1 s. `bin/dnw-drive` already keys runtimes by the drive lock hash under `$DNW_DRIVE_HOME/deps/<key>` with a ready marker and prunes old keys, so a per-runner directory that survives jobs removes the download.

## What changes

- On a self-hosted runner the shard job sets `DNW_DRIVE_HOME` to `$RUNNER_TOOL_CACHE/dnw-drive` (per runner instance, so two runners never share a key directory) and skips the `actions/cache` restore.
- GitHub-hosted jobs keep the cache and `$RUNNER_TEMP/dnw-drive-runtime`.
- The `dedupe` job stops requiring the macOS self-hosted cache key, which nothing saves any more; the Linux key stays. The pending fix-61 delta is amended to say so.

## Trust

Same-repo user pull request jobs already run on these runners and share the runner user's persistent home (uv Python directory, npm, tool cache), so a persistent runtime does not widen what a pull request job can touch.
