#!/bin/bash

cr_git() {
  git -c core.fsmonitor= -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null \
    -c core.pager=cat -c core.quotepath=false -c diff.external= "$@"
}
