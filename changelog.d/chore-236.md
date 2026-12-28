tests/run-all.sh gives each suite its own TMPDIR under the run's work directory, so temp dirs a suite never cleans up (and those left by a timed-out or interrupted run) are removed when the run ends.
