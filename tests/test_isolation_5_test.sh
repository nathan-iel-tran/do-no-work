#!/bin/bash
set -euo pipefail
# shellcheck source=tests/isolation_lib.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/isolation_lib.sh"
iso_main 5
