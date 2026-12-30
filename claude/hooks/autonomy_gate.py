#!/usr/bin/env python3
"""autonomy-gate in one python process: strip heredocs, tamper scan, dial, push-guard verdict.
Port of autonomy-gate.sh; behaviour is meant to be identical."""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SEP, RDR = "\x01S", "\x01R"
TGT_RE = re.compile(r"\.claude/(autonomy-level([^-.A-Za-z0-9_]|\Z)|hooks)|do-no-work/claude/hooks(/|\Z)|(^|/)autonomy-level([^-.A-Za-z0-9_]|\Z)")
SKIP_WORDS = {"sudo", "command", "builtin", "exec", "nohup", "time", "env", "nice", "then", "do", "else", "if", "while", "!", "{", "("}
RE_ASSIGN = re.compile(r"[A-Za-z_].*=", re.S)
OPS_ALL = set("tee rm touch chmod chown chgrp truncate shred rmdir unlink mv vi vim nano emacs ex ed".split())
OPS_LAST = {"cp", "install", "ln", "rsync"}
SHELLS = {"bash", "sh", "zsh", "dash", "eval"}
INTERP = ("python", "node", "ruby", "perl", "php", "lua", "osascript")
RE_SED_I = re.compile(r"--in-place|-i|-[A-Za-z].*i", re.S)
RE_INTERP_FLAG = re.compile(r"-[cerE]|-[A-Za-z].*[cerE]", re.S)
RE_SH_C = re.compile(r"-c|-[A-Za-z].*c", re.S)
KEYWORDS = re.compile(r"push|merge|api|graphql|update-ref|send-pack|commit|verify|hookspath|SKIP=|HUSKY=|GIT_CONFIG|alias"
                      r"|(^|[^A-Za-z0-9_-])(git|gh)[ \t\n\r\f\v][^;&|]*[$`{]", re.I | re.A)
LEGACY = [re.compile(p) for p in (
    r">>?[^&;|]*T",
    r"[ \t\r\f\v](tee|cp|mv|rm|ln|chmod|chown|truncate|install|dd)[ \t\r\f\v][^&;|]*T",
    r"sed[ \t\r\f\v]+-i[^&;|]*T",
    r"\b(vi|vim|nano|emacs|ex|ed)\b[^&;|]*T")]
LEGACY = [re.compile(r.pattern.replace("T", r"\.claude/(autonomy-level|hooks/)")) for r in LEGACY]


def legacy_tamper(s):
    for line in s.split("\n"):
        for r in LEGACY:
            if r.search(line):
                return True
    return False


def tokenize(s):
    """Same state machine as the bash tokenizer. Returns (tokens, closed)."""
    tok, cur, have, qs, i, n = [], [], False, "", 0, len(s)
    while i < n:
        c = s[i]
        if qs:
            if c == qs:
                qs = ""
            elif qs == '"' and c == "\\":
                i += 1
                cur.append(s[i:i + 1])
            else:
                cur.append(c)
        elif c == "\\":
            i += 1
            cur.append(s[i:i + 1]); have = True
        elif c == "'" or c == '"':
            qs = c; have = True
        elif c == " " or c == "\t":
            if have: tok.append("".join(cur))
            cur = []; have = False
        elif c == "\n" or c == ";" or c == "|":
            if have: tok.append("".join(cur))
            cur = []; have = False
            tok.append(SEP)
        elif c == "&":
            if have: tok.append("".join(cur))
            cur = []; have = False
            if s[i + 1:i + 2] == ">":
                i += 1
                if s[i + 1:i + 2] == ">":
                    i += 1
                tok.append(RDR)
            else:
                tok.append(SEP)
        elif c == ">":
            cs = "".join(cur)
            if cs.isascii() and cs.isdigit() or cs == "":
                cur = []; have = False
            if have: tok.append("".join(cur))
            cur = []; have = False
            if s[i + 1:i + 2] in (">", "|"):
                i += 1
            if s[i + 1:i + 2] == "&":
                i += 1
                if s[i + 1:i + 2] in ("0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "-"):
                    i += 1; continue
            tok.append(RDR)
        elif c == "<":
            if have: tok.append("".join(cur))
            cur = []; have = False
        else:
            cur.append(c); have = True
        i += 1
    if have:
        tok.append("".join(cur))
    return tok, not qs


class Scan:
    def __init__(self):
        self.cwdmode = "none"
        self.words = []
        self.ci = 0

    def is_target(self, t):
        if TGT_RE.search(t):
            return True
        if self.cwdmode == "hooks":
            return not (t[:1] in ("/", "~", "$", "-"))
        if self.cwdmode == "claude":
            return t == "hooks" or t.startswith("hooks/")
        return False

    def set_cwd(self, a):
        if a.endswith((".claude/hooks", ".claude/hooks/", "do-no-work/claude/hooks", "do-no-work/claude/hooks/")):
            self.cwdmode = "hooks"
        elif a.endswith((".claude", ".claude/")):
            self.cwdmode = "claude"
        elif a in ("hooks", "hooks/"):
            self.cwdmode = "hooks" if self.cwdmode == "claude" else "none"
        elif a == "..":
            self.cwdmode = "claude" if self.cwdmode == "hooks" else "none"
        else:
            self.cwdmode = "none"

    def check_ops(self, mode):
        last, tdir, w = "", False, self.words
        for t in w[self.ci + 1:]:
            if tdir:
                tdir = False
                if self.is_target(t): return True
                continue
            if t == "-t": tdir = True
            elif t.startswith("--target-directory="):
                if self.is_target(t.split("=", 1)[1]): return True
            elif t.startswith("-"): pass
            else:
                if mode == "all" and self.is_target(t): return True
                last = t
        return mode == "last" and last != "" and self.is_target(last)

    def check_sed(self):
        inplace, script, hit, w, j = False, False, False, self.words, self.ci + 1
        while j < len(w):
            t = w[j]
            if t in ("-e", "-f", "--expression", "--file"):
                script = True; j += 1
            elif RE_SED_I.match(t):
                inplace = True
            elif t.startswith("-"): pass
            elif not script: script = True
            elif self.is_target(t): hit = True
            j += 1
        return inplace and hit

    def check_dd(self):
        return any(t.startswith("of=") and self.is_target(t[3:]) for t in self.words[self.ci + 1:])

    def check_interp(self):
        flag = hit = False
        for t in self.words[self.ci + 1:]:
            if RE_INTERP_FLAG.match(t): flag = True
            if TGT_RE.search(t): hit = True
        return flag and hit

    def check_shell(self):
        code, take, w = "", False, self.words
        is_eval = w[self.ci].rsplit("/", 1)[-1] == "eval"
        for t in w[self.ci + 1:]:
            if is_eval:
                code += " " + t; continue
            if take:
                code = t; break
            if RE_SH_C.match(t): take = True
        return code != "" and tamper_scan(code)

    def check_words(self):
        w = self.words
        wn = len(w)
        ci = 0
        while ci < wn and (w[ci] in SKIP_WORDS or RE_ASSIGN.match(w[ci])):
            ci += 1
        self.ci = ci
        if ci >= wn:
            return False
        cmd = w[ci].rsplit("/", 1)[-1]
        for p in ("$(", "(", "{"):
            if cmd.startswith(p): cmd = cmd[len(p):]
        if cmd in ("cd", "pushd"):
            self.set_cwd(w[ci + 1] if ci + 1 < wn else "")
            return False
        if cmd in OPS_ALL: return self.check_ops("all")
        if cmd in OPS_LAST: return self.check_ops("last")
        if cmd in ("sed", "gsed"): return self.check_sed()
        if cmd == "dd": return self.check_dd()
        if cmd.startswith(INTERP): return self.check_interp()
        if cmd in SHELLS: return self.check_shell()
        return False

    def check_segment(self, tok, a, b):
        self.words = []
        j = a
        while j < b:
            t = tok[j]
            if t == RDR:
                j += 1
                if j < b and self.is_target(tok[j]): return True
            else:
                self.words.append(t)
            j += 1
        return self.check_words()


def tamper_scan(s):
    tok, closed = tokenize(s)
    if not closed:
        return legacy_tamper(s)
    sc = Scan()
    start, n = 0, len(tok)
    for j in range(n + 1):
        if j == n or tok[j] == SEP:
            if j > start and sc.check_segment(tok, start, j): return True
            start = j + 1
    return False


CALL = {"cmd": "", "cwd": ""}


def emit(decision, reason, rule):
    if decision != "allow":
        try:
            load_module("guard_log").log("autonomy-gate", rule, decision, CALL["cmd"], CALL["cwd"])
        except Exception as e:
            sys.stderr.write(f"guard-log: helper failed, decision unchanged: {type(e).__name__}: {e}\n")
    sys.stdout.write(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": decision,
                                                        "permissionDecisionReason": reason}}, separators=(",", ":"), ensure_ascii=False) + "\n")
    sys.exit(0)


STATUS_WRITE = re.compile(r"\bgh\s+api\b[^;&|\n]*\bstatuses/[^;&|\n]*")
STATUS_WRITE_FLAGS = re.compile(r"(^|\s)(-f\S*|-F\S*|-X\S*|--field|--raw-field|--input|--method)([\s=]|$)")


def writes_commit_status(cmd):
    return any(STATUS_WRITE_FLAGS.search(m.group(0)) for m in STATUS_WRITE.finditer(cmd))


def load_module(name, filename=None):
    import importlib.util
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename or name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def load_guard():
    return load_module("push_guard", "push-guard.py")


def ask_status_write():
    emit("ask", "autonomy-gate: this writes a commit status through gh api. Only bin/review-pass may post independent-review.", "status-write")


def main():
    try:
        d = json.loads(sys.stdin.read())
        cmd = (d.get("tool_input") or {}).get("command") or ""
        if not isinstance(cmd, str):
            cmd = str(cmd)
    except Exception:
        emit("ask", "autonomy-gate: could not parse command (jq failed) — prompting.", "parse-failed")
    CALL.update(cmd=cmd, cwd=d.get("cwd") or "")
    cmd = cmd.rstrip("\n")
    g = load_guard()
    try:
        scmd = g.strip_heredocs(cmd).replace("\\\n", "")
    except Exception as e:
        emit("ask", f"autonomy-gate: push-guard could not parse command: {type(e).__name__}: {e}".replace('"', "'"), "pushguard-parse-failed")
    scmd = scmd.rstrip("\n")
    if tamper_scan(scmd):
        if "autonomy-level" in cmd or "$HOME" in cmd or "${HOME}" in cmd:
            emit("deny", "autonomy-gate: refusing to WRITE the autonomy dial from Bash. The user flips it with 'go less' / 'go full'.", "dial-write")
        emit("ask", "autonomy-gate: this writes a guard hook. Approve only if you asked for this hook change.", "hook-write")
    f = os.path.join(os.environ.get("HOME", ""), ".claude/autonomy-level")
    level = "full"
    if os.path.exists(f):
        try:
            level = "".join(open(f).read().split())
        except OSError:
            emit("ask", "autonomy-gate: state file unreadable — prompting.", "state-unreadable")
    flat = scmd.translate({ord(c): None for c in "\"'\\"})
    status_write = writes_commit_status(flat)
    if "$'" not in scmd and not KEYWORDS.search(flat):
        if status_write: ask_status_write()
        return
    v = g.verdict(scmd, d.get("cwd"), level == "less")
    kind, _, why = v.partition("\t")
    if kind == "OK":
        if status_write: ask_status_write()
        return
    if kind == "MAIN": emit("deny", f"autonomy-gate: {why}. Never push or merge to main/master; open a PR.", "push-main")
    if kind == "HOOK": emit("deny", f"autonomy-gate: {why}. Git hooks (gitleaks, commit-msg) must run; fix what they flag instead.", "git-hook-bypass")
    if kind == "PUSH": emit("deny", f"autonomy=less: PUSH blocked ({why}). The user pushes manually in less mode. Say 'go full' to restore.", "less-push")
    if kind == "MERGE": emit("deny", f"autonomy=less: MERGE blocked ({why}). Route this PR to a human. Say 'go full' to restore.", "less-merge")
    emit("ask", f"autonomy-gate: {why}", "push-guard-ask")


main()
