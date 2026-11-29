import hashlib, os, re, sys, time

_warned = False


def _warn(msg):
    global _warned
    if not _warned:
        _warned = True
        sys.stderr.write(f"guard-log: {msg}\n")


def log(hook, rule, decision, cmd="", cwd=""):
    home = os.environ.get("HOME", "")
    path = os.environ.get("CLAUDE_GUARD_LOG") or (os.path.join(home, ".claude/guard-log.jsonl") if home else "")
    if not os.path.isabs(path):
        _warn("no absolute log path (set HOME or CLAUDE_GUARD_LOG), entry not written")
        return
    repo = re.sub(r"[^A-Za-z0-9._-]", "_", os.path.basename((cwd or "").rstrip("/")))
    sha = hashlib.sha256(cmd.encode("utf-8", "replace")).hexdigest()[:12]
    line = '{"ts":"%s","hook":"%s","rule":"%s","decision":"%s","cmd_sha":"%s","cwd_repo":"%s"}\n' % (
        time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), hook, rule, decision, sha, repo)
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a") as f:
            f.write(line)
    except OSError as e:
        _warn(f"cannot write {path}: {e.strerror}, decision unchanged")
