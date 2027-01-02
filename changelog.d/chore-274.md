Six suites (team_roles, hooks, ci_wait, team_lander_gate, ci_tree_dedupe, team_mechanic) install their hot fake tools with stub_install, cutting `#!` execs that leak kernel memory on macOS CI.
