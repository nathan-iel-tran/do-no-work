safe-worktree-remove reads every process's cwd with one find instead of a readlink per process, cutting each in-use scan from about 0.8 s to 0.05 s of CPU
