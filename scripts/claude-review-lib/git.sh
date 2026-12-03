#!/bin/bash

cr_git() {
  git -c core.fsmonitor= -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null \
    -c core.pager=cat -c core.quotepath=false -c diff.external= "$@"
}

cr_git_isolated() {
  env -i PATH="$PATH" HOME=/nonexistent LC_ALL=C GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
    git --no-pager --literal-pathspecs -c core.fsmonitor= -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null \
    -c core.quotepath=false -c diff.external= "$@"
}
