Fake `gh` and `claude` in `tests/team_checks_fixture.sh` run through `stub_install` instead of `#!` files, cutting `#!` execs (each leaks 1 KiB of wired kernel memory on macOS CI).
