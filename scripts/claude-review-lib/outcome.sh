#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

outcome_compute() {
  jq -c -f "$CR_LIB_DIR/outcome.jq"
}

render_comment() {
  jq -r -f "$CR_LIB_DIR/render.jq"
}
