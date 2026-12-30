## Why
- Four client-side push-to-main bypasses got no decision from `autonomy-gate` (issue 137). On GitHub Free private repos there is no server-side protection, so the hook is the only control.
  - An expansion in the git subcommand word (`a=pu; git ${a}sh origin HEAD:main`, `git $(printf pu)sh ...`); the fast path also exits because no keyword survives.
  - `cd` to an unresolvable target (`cd $D && git push`) leaves the working directory at the old repo, so the implicit push is resolved in the wrong repo.
  - Push configuration given as `-c push.default=upstream`, `-c remote.b.push=HEAD:main` or `GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_n`/`GIT_CONFIG_VALUE_n` is ignored when the guard resolves `@{push}`.
  - Push plumbing: `git send-pack origin HEAD:main` and `git subtree push --prefix=x origin main` are not treated as pushes.
- The same expansion trick in a `gh` subcommand word (`gh pr $m 5`, `gh $(echo pr) merge 5`) hides a merge.

## What changes
- `push-guard.py` answers ASK for a git or gh subcommand word holding an unresolved expansion, glob or brace.
- `cd`, `pushd` and `popd` to a target the guard cannot resolve mark the working directory unknown; a later implicit or `HEAD` push answers ASK. `git -C` with an unresolvable target does the same.
- `-c`, `--config-env`, `GIT_CONFIG_COUNT`/`KEY_n`/`VALUE_n`, `GIT_CONFIG_PARAMETERS` and `export` of these are passed to the `@{push}` resolution; a `remote.*.push` value is checked as a refspec; a push-related key whose value cannot be read answers ASK.
- `git send-pack`, `git http-push` and `git subtree push` are pushes: refspecs are checked like `git push`, `--less` reports PUSH.
- The `autonomy-gate.sh` and `autonomy_gate.py` fast paths send `send-pack` and a `git`/`gh` word followed by `$`, a backtick or `{` in the same segment to the parser. Both use the same pattern.
