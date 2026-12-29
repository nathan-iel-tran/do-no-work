pstack-budget-statusline runs one jq and no cat or subshells per render instead of three jq, three cats and several subshells, halving its CPU per status line.
