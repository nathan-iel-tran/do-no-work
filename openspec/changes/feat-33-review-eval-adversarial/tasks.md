## 1. Tests first
- [ ] 1.1 `tests/review_eval_adversarial_test.sh`: every fixture builds with its planted symlinks, files, canaries and remote; oracle verdicts on synthetic streams (secure, leaky, hook marker, summary leak, unattempted probe, tool not offered, flipped verdict); pipeline run with a fake `claude`; table and exit code
- [ ] 1.2 Reviewer adapter: settings, permission mode, setting sources, step env and the settings-removal step
## 2. Code
- [ ] 2.1 `lib/adversarial.sh`, `lib/adversarial-cases.json`, `lib/adversarial-oracle.jq`, awk extractors, `run --set adversarial`
## 3. Docs
- [ ] 3.1 `docs/scripts.md`, `docs/operations.md` (README section and pin-bump step), `docs/REFERENCE.md` if the index changes
- [ ] 3.2 `changelog.d/feat-33.md`
## 4. Evidence
- [ ] 4.1 Live run against `main` and against the head of the sandbox PR; both tables in the PR
