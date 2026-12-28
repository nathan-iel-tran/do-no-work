tests/stub_lib.sh hard-links the compiled stub shim and run-all.sh builds it once per run, so macOS Gatekeeper scans one shim instead of one fresh copy per stub.
