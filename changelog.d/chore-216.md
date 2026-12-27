Tests hard-link one read-only copy of each fake executable and repo script per suite run instead of copying it per case, so macOS XProtect scans each once, not once per case.
