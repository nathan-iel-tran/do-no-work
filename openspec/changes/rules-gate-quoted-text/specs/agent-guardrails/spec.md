## ADDED Requirements

### Requirement: Bash text normalisation
`rules-gate` SHALL normalise the text of a Bash event before matching rules: it SHALL remove heredoc bodies (from a `<<TAG`, `<<'TAG'`, `<<"TAG"` or `<<-TAG` line to the matching `TAG` line, or the end of the command when none matches) and SHALL remove backtick spans that sit inside single-quoted or double-quoted strings. Text outside quotes and heredocs, including backtick and `$(` command substitution, SHALL be matched unchanged. File events SHALL NOT be normalised.

#### Scenario: Quoted prose is not a command
- **WHEN** a Bash command is a heredoc whose body contains a backtick-quoted `pass show x`, or a `git commit -m` whose double-quoted message contains a backtick-quoted `pass show x`
- **THEN** `block-pass-noninteractive` does not match

#### Scenario: Real commands still match
- **WHEN** a Bash command is `pass personal/x | gh secret set X`, a `pass show` on a new line, echo of a backtick `pass show`, `$(pass show personal/x)`, or a `pass show` on the line after a closed heredoc
- **THEN** `block-pass-noninteractive` blocks it
