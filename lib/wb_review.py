"""wb-ship's review step: the gate before the push, and an AI review posted on the pull request.

A repo opts in with .workbench/review.toml on its default branch:

  gate = "scripts/check-leaks.sh"   # run in the worktree before the push; a failure stops it

With the file, a fresh read-only claude -p also reviews each pushed commit and its findings go on
the pull request as a comment. Neither decides a merge: wb-ship never merges, and which pull
requests wait for a person is the repo's own call on GitHub. The default branch's copy counts,
never the branch's, so a branch can't drop its own gate; a file that doesn't load stops the push.
"""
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
    """(rules, why): rules is {"gate": str|None, "warnings": [str]} from origin/BASE's
    review.toml, else None with why (None when the repo has no such file)."""
    rc, text, err = _run(["git", "-C", top, "show", f"origin/{base}:{CONFIG}"])
    if rc:
        return None, None
    try:
        data = tomllib.loads(text)
        gate = data.get("gate")
        if gate is not None and not isinstance(gate, str):
            raise ValueError("gate must be a string")
    except (tomllib.TOMLDecodeError, ValueError) as e:
        return None, f"{CONFIG} on {base} doesn't load ({e})"
    warnings = []
    if "guard" in data:
        # what once decided which pull requests waited for the owner; that's the repo's now
        warnings.append(f"{CONFIG} on {base} has [[guard]] tables, which are no longer read: "
                        "wb-ship never merges, so which pull requests wait for a person is the repo's call on GitHub.")
    return {"gate": gate, "warnings": warnings}, None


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
    """The reviewer's answer: the JSON object the prompt asks for, alone, in a ```json fence, or
    ending the answer after a line of prose (it often says what it's doing first)."""
    m = re.search(r"```(?:json)?\s*(\{.*\})\s*```", text, re.S)
    raw = m.group(1) if m else text.strip()
    try:
        data = json.loads(raw)
    except ValueError:
        start = raw.find('{"summary"')
        try:
            data = json.loads(raw[start:]) if start > 0 else None
        except ValueError:
            data = None
        if data is None:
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
