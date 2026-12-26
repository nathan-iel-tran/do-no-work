The `investigator` agent measures a lane, ranks what to fix and hands each fix to a foreground `implementer` batch, so its builders never outlive it, and hands back once with findings and PR tables.
