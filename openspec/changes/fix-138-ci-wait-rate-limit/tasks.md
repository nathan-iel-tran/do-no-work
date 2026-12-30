## 1. Tests first
- [x] 1.1 `tests/ci_wait_test.sh`: primary limit resets inside the timeout, beyond it, secondary limit both ways, rate-limit lookup fails, other gh error unchanged
- [x] 1.2 `tests/ci_wait_test.sh`: limit outlasts a past reset to the timeout, interval longer than the time left, limit clears before the reported reset, last results on a rate-limited timeout, non-numeric env values and reset
## 2. Code
- [x] 2.1 `bin/ci-wait`
## 3. Docs
- [x] 3.1 `docs/scripts.md` ci-wait bullets
- [x] 3.2 `changelog.d/fix-138.md`
