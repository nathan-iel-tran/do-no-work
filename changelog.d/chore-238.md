tests/stop_typecheck_test.sh installs its ruff, uv and tsc fakes with stub_install instead of writing fresh `#!` files, cutting the first-run Gatekeeper scans it causes on macOS.
