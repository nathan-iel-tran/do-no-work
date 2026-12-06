## ADDED Requirements

### Requirement: Review input files
`scripts/claude-review-inputs.sh` SHALL write the pull request's title, body and commit messages (the commits in `BASE_REV..HEAD_SHA`) to `pr-title.txt`, `pr-body.md` and `commit-messages.txt` in the directory named by its argument. Each file SHALL be wrapped between a begin line and an end line that carry the same random per-run value, and the script SHALL append `fence=<value>` to `GITHUB_OUTPUT` when it is set. The title and body SHALL arrive through the environment, never through arguments or the shell line, so their text is never executed. The script SHALL remove and recreate the output directory first, so a file, directory or symlink a pull request committed at that path is never written through. It SHALL fail when `BASE_REV`, `HEAD_SHA` or the directory argument is missing.

#### Scenario: Fenced files
- **WHEN** the script runs for a pull request with a title, a body and commits
- **THEN** each of the three files opens with the begin line and closes with the end line, and the text between is the title, body or commit messages verbatim

#### Scenario: Forged closing line
- **WHEN** the pull request body contains a line that looks like an end fence
- **THEN** it differs from the real fence, which is random per run, and the file still has exactly one real begin and one real end line

#### Scenario: Committed symlink at an input path
- **WHEN** the pull request commits `.claude-review-input/pr-body.md`, or `.claude-review-input` itself, as a symlink
- **THEN** the file or directory the link points to is untouched and the body is written to a regular file in a fresh directory

#### Scenario: Leftover files
- **WHEN** the output directory already holds a file the pull request left there
- **THEN** the file is gone after the script runs

### Requirement: Review findings collection
`scripts/claude-review-collect.sh` SHALL write two files into a recreated output directory and nothing else. `structured-output.json` SHALL hold the model's structured output with token-shaped strings in every string value redacted (Anthropic keys, GitHub tokens, AWS access keys, private key blocks, base64-like secrets), and SHALL be empty when the output is not valid JSON. `execution-facts.json` SHALL be computed by the script from the action's execution file and SHALL hold only the run state (`ok`, `unfinished`, `missing` or `unparseable`), the files the model read with their windows, the paths it searched, the changed lines the diff wrapper's `diff` or `log` output showed, and the diff headers it saw, never transcript text. The script SHALL NOT keep the raw execution log. It SHALL report a missing or unparseable execution file in the facts instead of failing.

#### Scenario: Secret-shaped strings in the findings
- **WHEN** the model's output contains an Anthropic key, a GitHub token, an AWS access key, a private key block or a long base64-like secret
- **THEN** none of them is in `structured-output.json`, the JSON keeps its shape and the text around a redacted key block survives

#### Scenario: No raw log
- **WHEN** the execution file holds secret-shaped text in a tool result
- **THEN** the output directory holds only the two files and neither carries that text

#### Scenario: Missing or unreadable execution file
- **WHEN** the execution file is absent, empty or not valid JSON
- **THEN** the facts state is `missing` or `unparseable` and the script still exits 0

#### Scenario: Output that is not JSON
- **WHEN** the model output is empty or not valid JSON
- **THEN** `structured-output.json` is empty and the raw text is not kept
