## Why
- team-watch#28: the engineer's run ended and wrote its result at 05:18:45Z, but the dispatcher finalised it and freed the slot at 05:28:15Z, 570 s later, because only the next timer tick reaps.
- team-watch#33: each stage (engineer end, chief answer, answer resume, handoff resume) waited a full tick, about 10 minutes per hop.

## What changes
- When a run is started, `team-dispatch` also starts a small detached watcher with the dispatcher's own environment. When the run's exit file appears it runs one tick of the same `team-dispatch` script, which reaps and schedules as any tick does.
- A tick that finds the lock held exits 3; the watcher retries every 5 seconds, up to 60 times, so a tick that was already running when the run exited is followed by one that sees the exit file.
- When the run exits non-zero or without a pr result (handoff, question, blocked, failed) the watcher waits 60 seconds before the tick, so a run that fails or hands off at once cannot claim and resume in a tight loop.
- The kicked tick's output goes to `reap-kick.log` in the state directory, not into a run's log. A tick that cannot run (config error, 60 lock retries) is also written to the run's log; the timer stays the fallback.
- The watcher starts only when the config key `reap_on_exit` is true (default false, set in `examples/team/config.json`), so existing hosts and tests that run real ticks never race a kicked one until the owner opts in.
