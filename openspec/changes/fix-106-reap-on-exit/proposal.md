## Why
- team-watch#28: the engineer's run ended and wrote its result at 05:18:45Z, but the dispatcher finalised it and freed the slot at 05:28:15Z, 570 s later, because only the next timer tick reaps.
- team-watch#33: each stage (engineer end, chief answer, answer resume, handoff resume) waited a full tick, about 10 minutes per hop.

## What changes
- When a run is started, `team-dispatch` also starts a small detached watcher with the dispatcher's own environment. When the run's exit file appears it runs one tick of the same `team-dispatch` script, which reaps and schedules as any tick does.
- A tick that finds the lock held exits 3; the watcher retries every 5 seconds, up to 60 times, so a tick that was already running when the run exited is followed by one that sees the exit file.
- A tick that cannot run (config error, 60 lock retries) is written to the run's log; the timer stays the fallback.
- `TEAM_REAP_ON_EXIT=0` in the dispatcher's environment starts no watcher. The test fixtures set it so their own ticks never race a kicked one.
