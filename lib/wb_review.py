"""wb-ship's review step: where the risk is (.workbench/review.toml), the AI review, the brief.

A repo opts in with .workbench/review.toml on its default branch:

  gate = "scripts/check-leaks.sh"   # run in the worktree before the push; a failure stops it
  [[guard]]
  risk = "could lose work"          # what a change here could do
  check = "nothing is removed unless it is merged and clean"   # what the owner should look at
  paths = ["bin/end-session", "lib/**"]                         # fnmatch, * crosses folders

The default branch's copy counts, never the branch's: a pull request can't loosen the rules it is
judged by. Without the file nothing merges unasked; a file that doesn't load fails closed the same way.
"""
import fnmatch
import json
import os
import pwd
import re
import signal
import shutil
import subprocess
import time
import tomllib

CONFIG = ".workbench/review.toml"
BRIEF_OPEN, BRIEF_CLOSE = "<!-- wb-brief -->", "<!-- /wb-brief -->"
BRIEF_RE = re.compile(re.escape(BRIEF_OPEN) + r".*?" + re.escape(BRIEF_CLOSE) + r"\n*", re.S)
HERE = os.path.dirname(os.path.realpath(__file__))
PROMPT = os.path.join(HERE, "..", "prompts", "pr-review.txt")
# As wb-groom's judge_env: the basics, what Claude Code authenticates with, the test fake's knobs.
# Nothing else from the session (GITHUB_TOKEN, cloud keys) reaches a process reading the diff.
ENV_KEEP = ("PATH", "HOME", "USER", "LOGNAME", "SHELL", "LANG", "TMPDIR",
            "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_OAUTH_TOKEN")
DENY = ["Bash", "Edit", "Write", "NotebookEdit", "WebFetch", "WebSearch", "Agent"]


def _run(cmd, cwd=None, timeout=60):
    try:
        p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError) as e:
        return 1, "", str(e)
    return p.returncode, p.stdout, p.stderr.strip()


# --- the rules ---

def load(top, base):
    """(rules, why): rules is {"gate": str|None, "guards": [{risk, check, paths}]} from
    origin/BASE's review.toml, else None with why (None when the repo has no such file)."""
    rc, text, err = _run(["git", "-C", top, "show", f"origin/{base}:{CONFIG}"])
    if rc:
        return None, None
    try:
        data = tomllib.loads(text)
        gate = data.get("gate")
        guards = []
        for g in data.get("guard", []):
            paths = g["paths"]
            if not (isinstance(paths, list) and all(isinstance(p, str) for p in paths)):
                raise ValueError("a guard's paths must be a list of strings")
            guards.append({"risk": str(g["risk"]), "check": str(g.get("check", "")), "paths": paths})
        if gate is not None and not isinstance(gate, str):
            raise ValueError("gate must be a string")
    except (tomllib.TOMLDecodeError, KeyError, TypeError, ValueError) as e:
        return None, f"{CONFIG} on {base} doesn't load ({e})"
    return {"gate": gate, "guards": guards}, None


def changed(top, base):
    """Every path the branch touches against BASE, both sides of a rename; None when git can't say."""
    rc, out, _ = _run(["git", "-C", top, "diff", "--no-renames", "--name-only", f"origin/{base}...HEAD"])
    return None if rc else [l for l in out.splitlines() if l]


def touched(rules, files):
    """[(guard, [its files])] for each guard a changed file falls under."""
    hits = []
    for g in rules["guards"]:
        mine = [f for f in files if any(fnmatch.fnmatchcase(f, p) for p in g["paths"])]
        if mine:
            hits.append((g, mine))
    return hits


# --- private names, before anything the reviewer wrote goes on a public pull request ---

def leak_terms(main):
    """The words check-leaks.sh greps for (keep the two in step), or None when they can't be read."""
    spaces = os.environ.get("WB_SPACES") or os.path.join(HERE, "..", "bin", "wb-spaces")
    rc, out, _ = _run([spaces, "--leak-terms"])
    if rc:
        return None
    terms = out.splitlines()
    terms.append(pwd.getpwuid(os.getuid()).pw_name)  # id -un
    terms += _run(["git", "-C", main, "config", "--get-all", "user.email"])[1].splitlines()
    own = os.path.basename(main).removesuffix(".git").casefold()  # the repo's own name is public
    return sorted({t.strip() for t in terms if len(t.strip()) >= 3 and t.strip().casefold() != own
                   and not t.strip().lower().endswith("@users.noreply.github.com")})


def leaks(text, terms):
    """The terms TEXT names, as whole words in any case (grep -w -i)."""
    return [t for t in terms if re.search(r"(?<![A-Za-z0-9_])" + re.escape(t) + r"(?![A-Za-z0-9_])", text, re.I)]


# --- the reviewer: a fresh claude -p that didn't write the change, read-only, one per commit ---

class Reviewer:
    """Runs detached, so a wb-ship that stops at its deadline (exit 11) leaves it working and the
    next run, on the same commit, picks up its answer instead of starting again."""

    def __init__(self, head):
        root = os.environ.get("WB_REVIEW_DIR") or os.path.expanduser("~/.cache/workbench/reviews")
        self.dir = os.path.join(root, head)
        self.rc_path = os.path.join(self.dir, "rc")
        self.out_path = os.path.join(self.dir, "out.json")
        self.timeout = float(os.environ.get("WB_REVIEW_TIMEOUT", "900"))
        _prune(root)

    def _pid(self):
        try:
            with open(os.path.join(self.dir, "pid")) as f:
                pid, started = f.read().split()
            return int(pid), float(started)
        except (OSError, ValueError):
            return None, None

    def running(self):
        pid, _ = self._pid()
        if pid is None or os.path.exists(self.rc_path):
            return False
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return False
        except PermissionError:
            pass
        return True

    def start(self, top, base, env, claude):
        """Starts it unless this commit has an answer or a live run already. Returns why it couldn't."""
        if os.path.exists(self.rc_path) or self.running():
            return None
        shutil.rmtree(self.dir, ignore_errors=True)
        os.makedirs(self.dir)
        rc, diff, err = _run(["git", "-C", top, "diff", f"origin/{base}...HEAD"], timeout=60)
        if rc:
            return f"couldn't diff the branch: {err}"
        diff_path = os.path.join(self.dir, "diff.patch")
        with open(diff_path, "w") as f:
            f.write(diff)
        try:
            with open(PROMPT) as f:
                prompt = f.read()
        except OSError as e:
            return f"couldn't read the reviewer's prompt: {e}"
        prompt = prompt.replace("{diff}", diff_path).replace("{base}", base)
        allow = [f"Read(/{os.path.realpath(top)}/**)", f"Read(/{os.path.realpath(self.dir)}/**)"]
        settings = json.dumps({"permissions": {"allow": allow, "deny": DENY}})
        argv = [claude, "-p", "--setting-sources", "", "--strict-mcp-config", "--permission-mode", "dontAsk",
                "--tools", "Read,Grep,Glob", "--no-session-persistence", "--output-format", "json",
                "--settings", settings, "--allowedTools", *allow, "--add-dir", self.dir, "--", prompt]
        # sh writes rc only once claude has exited, so rc's presence means the answer is whole.
        wrap = ['sh', '-c', '"$@" > "$WB_R/out.json" 2> "$WB_R/err.txt"; echo $? > "$WB_R/rc.tmp"; '
                'mv "$WB_R/rc.tmp" "$WB_R/rc"', 'sh', *argv]
        try:
            p = subprocess.Popen(wrap, cwd=top, env={**env, "WB_R": self.dir}, stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError as e:
            return f"couldn't start {claude}: {e}"
        with open(os.path.join(self.dir, "pid"), "w") as f:
            f.write(f"{p.pid} {time.time()}")
        return None

    def wait(self, deadline):
        """True once it has finished (or was stopped for running past WB_REVIEW_TIMEOUT)."""
        while True:
            if os.path.exists(self.rc_path):
                return True
            pid, started = self._pid()
            if started is not None and time.time() - started > self.timeout:
                try:
                    os.killpg(pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
                with open(self.rc_path, "w") as f:
                    f.write("timeout")
                return True
            if not self.running():
                return os.path.exists(self.rc_path)
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.2)

    def result(self):
        """{"summary", "findings": [{severity, file, line, summary}]}, or {"error": why}."""
        try:
            with open(self.rc_path) as f:
                rc = f.read().strip()
        except OSError:
            return {"error": "it stopped without an answer"}
        if rc == "timeout":
            return {"error": f"it ran past {int(self.timeout)}s and was stopped"}
        if rc != "0":
            return {"error": f"claude exited {rc}"}
        try:
            with open(self.out_path) as f:
                outer = json.load(f)
        except (OSError, ValueError):
            return {"error": "its output wasn't JSON"}
        if not isinstance(outer, dict) or outer.get("is_error") or not isinstance(outer.get("result"), str):
            return {"error": "claude reported an error"}
        return parse(outer["result"])


def parse(text):
    """The reviewer's answer: the JSON object the prompt asks for, alone or in a ```json fence."""
    m = re.search(r"```(?:json)?\s*(\{.*\})\s*```", text, re.S)
    raw = m.group(1) if m else text.strip()
    try:
        data = json.loads(raw)
    except ValueError:
        return {"error": "its answer wasn't the JSON asked for"}
    findings = data.get("findings") if isinstance(data, dict) else None
    if not isinstance(findings, list) or not isinstance(data.get("summary", ""), str):
        return {"error": "its answer wasn't the JSON asked for"}
    out = []
    for f in findings:
        if not isinstance(f, dict) or not isinstance(f.get("summary"), str):
            return {"error": "its answer wasn't the JSON asked for"}
        sev = f.get("severity") if f.get("severity") in ("important", "nit") else "important"  # unsure: the strict side
        out.append({"severity": sev, "file": str(f.get("file") or ""), "line": f.get("line"),
                    "summary": f["summary"]})
    return {"summary": data.get("summary", ""), "findings": out}


def _prune(root, days=30):
    try:
        for name in os.listdir(root):
            p = os.path.join(root, name)
            if time.time() - os.path.getmtime(p) > days * 86400:
                shutil.rmtree(p, ignore_errors=True)
    except OSError:
        pass


def marker(head):
    return f"<!-- wb-review sha={head} -->"


def comment(head, review):
    lines = [marker(head), f"**AI review** of `{head[:12]}`, by a fresh read-only Claude session that "
             "didn't write the change.", ""]
    if review.get("summary"):
        lines += [review["summary"], ""]
    for f in review["findings"]:
        where = f["file"] + (f":{f['line']}" if f.get("line") not in (None, "") else "")
        lines.append(f"- **{f['severity']}** `{where}`: {f['summary']}" if where else f"- **{f['severity']}** {f['summary']}")
    if not review["findings"]:
        lines.append("No findings.")
    return "\n".join(lines) + "\n"


def important(review):
    return [f for f in review.get("findings", []) if f["severity"] == "important"]


def brief(hits, found):
    """The two-to-three-line 'what to check' block for the top of a risky pull request."""
    lines = [BRIEF_OPEN, "> **Waits for the owner.** What to check:"]
    for g, files in hits:
        names = ", ".join(f"`{f}`" for f in files[:4]) + (f" and {len(files) - 4} more" if len(files) > 4 else "")
        lines.append(f"> - {g['risk']} ({names})" + (f": {g['check']}" if g["check"] else ""))
    if found:
        n = len(found)
        lines.append(f"> - the AI review has {n} important finding{'s' if n != 1 else ''} (in its comment below)")
    return "\n".join(lines + [BRIEF_CLOSE]) + "\n\n"


def with_brief(body, block):
    """BODY with its old brief taken off and BLOCK (or nothing) put at the top."""
    rest = BRIEF_RE.sub("", body or "").lstrip("\n")
    return (block or "") + rest
