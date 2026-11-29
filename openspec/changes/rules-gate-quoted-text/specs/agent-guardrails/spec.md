## ADDED Requirements

### Requirement: Bash text normalisation
`rules-gate` SHALL normalise the text of a Bash event before matching rules: it SHALL remove the bodies of heredocs with a quoted tag (a `<<'TAG'`, `<<"TAG"`, `<<-'TAG'` or `<<-"TAG"` operator that sits outside quotes and outside `((` arithmetic, and is not part of `<<<`), from the line after the operator to the matching `TAG` line, and SHALL keep the lines when no `TAG` line exists. Quote state SHALL carry across lines and `#` comments SHALL be ignored when locating the operator. A heredoc whose line has `sh`, `bash`, `zsh`, `dash`, `eval` or `source` before the operator SHALL keep its body, because that body runs. Normalisation SHALL run in time linear in the command length. Bodies of unquoted-tag heredocs SHALL be kept because the shell expands `$(...)` and backticks in them. It SHALL remove backtick spans that sit inside single-quoted or double-quoted strings. Text outside quotes and heredocs, including backtick and `$(` command substitution, SHALL be matched unchanged. File events SHALL NOT be normalised.

#### Scenario: Quoted prose is not a command
- **WHEN** a Bash command is a heredoc whose body contains a backtick-quoted `pass show x`, or a `git commit -m` whose double-quoted message contains a backtick-quoted `pass show x`
- **THEN** `block-pass-noninteractive` does not match

#### Scenario: Real commands still match
- **WHEN** a Bash command is `pass personal/x | gh secret set X`, a `pass show` on a new line, echo of a backtick `pass show`, `$(pass show personal/x)`, or a `pass show` on the line after a closed heredoc, a here-string, `$((1<<N))`, a quoted `<<'EOF'` string or an unterminated heredoc, or a `$(pass show x)` or backtick inside an unquoted-tag heredoc
- **AND** only the head and tail windows of an oversized command are normalised
- **THEN** `block-pass-noninteractive` blocks it
