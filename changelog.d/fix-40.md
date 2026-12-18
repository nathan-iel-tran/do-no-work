A bash 3.2 job notice no longer leaks when `dnw-verify` times out a script (the watcher is disowned, so only the `wait` on the script itself can report a signal).
