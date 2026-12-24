A push to `main` skips its two test jobs when a merge group already passed both on the same commit, read from the GitHub API; with no such run, a red job or an API error the tests run as before.
