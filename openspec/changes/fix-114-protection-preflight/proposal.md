## Why
- On 27 Dec 2026 team-dispatch claimed nathan-iel-tran/personal-website#259 (removed `ready`, added `claimed:eng`), minted a token and only then failed the run at 06:08:35Z: `cannot verify the protection of the default branch main of nathan-iel-tran/personal-website: gh: Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)`.
- The repo is private on a GitHub Free account, where neither rulesets nor branch protection can exist, so the run could never have passed. It burned the issue (`failed`, runs=1) and an engineer slot for nothing.
- The protection read sits in `prepare_clone`, after `claim_issue`. Nothing checks it before the claim, and the 403 text does not say the plan is the cause.

## What changes
- `consider()` reads the default branch protection once per repo per tick before the claim (and before a dry run reports `would claim`). When GitHub answers the plan-limit 403 the repo is skipped with a plain reason and the issue is left untouched: still `ready`, no claim, no run record.
- The plan-limit 403 gets one plain message in every place the protection is read: the repo is private on a plan without branch protection, so the team cannot work it until the owner makes it public, upgrades the plan or removes it from scope.
- Every other protection failure (not protected, API errors) keeps its current wording and its current path, a failed run with `needs-human`. The in-launch check in `prepare_clone` stays, because the head can change between preflight and launch. The protection requirement itself is unchanged.
