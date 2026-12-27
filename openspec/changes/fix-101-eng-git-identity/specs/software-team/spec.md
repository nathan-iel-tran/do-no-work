## ADDED Requirements

### Requirement: Engineer commit identity
Every engineer run SHALL start with `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` in its environment, set where the credential helper is set, so a plain `git commit` in the run's worktree succeeds. Variables of those names inherited through `eng_env` SHALL be dropped. The identity SHALL be the `eng_git_identity` config object (`name` and `email`) when set, else the engineer GitHub App's bot: name `<app-slug>[bot]` and email `<bot-user-id>+<app-slug>[bot]@users.noreply.github.com`, resolved from GitHub once per run, in the same sequence that mints the token, and not per commit: the App slug with the App JWT, the bot user's id with the minted installation token (GitHub accepts an App JWT only on App endpoints). Both values SHALL be non-empty, free of control characters, angle brackets and surrounding whitespace, and the email SHALL hold exactly one `@`. When no identity resolves or a value fails that check, the run SHALL be refused as `blocked` before a worktree is made, with the reason logged and recorded. The dispatcher SHALL NOT fall back to the host user's identity, an identity taken from `git log`, or a default of its own.

#### Scenario: Bot identity by default
- **WHEN** no `eng_git_identity` is set and GitHub names the App `eng-app` with bot user id 777
- **THEN** the engineer's author and committer are `eng-app[bot]` and `777+eng-app[bot]@users.noreply.github.com`

#### Scenario: Config override
- **WHEN** `eng_git_identity` is `{"name":"Team Bot","email":"bot@example.com"}`
- **THEN** author and committer are that identity and the bot is not looked up

#### Scenario: Unresolvable identity
- **WHEN** no override is set and GitHub does not answer the App or bot-user lookup
- **THEN** the run is `blocked` before a worktree is made, the reason says the identity could not be resolved and no engineer starts

#### Scenario: Control character refused
- **WHEN** `eng_git_identity.name` holds a newline or other control character
- **THEN** the config is rejected, and an identity that reaches the dispatcher with one is refused the same way as an unresolvable one
