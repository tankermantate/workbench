"""Publishing a space to GitHub: a private repo, main pushed, and from then on the space's CLAUDE.md
process pushes branches and opens pull requests (it branches on whether there's an origin).

The steps never prompt: check() says whether a space can be published and as what, publish() does
it. bin/wb-publish asks first, and so does wb-new-space's "something to ship"; both go through
here. 3.9-safe, like wb_newspace, which wb-new-space imports alongside it.
Spec: docs/specs/2026-11-21-new-space-design.md ("Publishing a space").
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import wb_doctor  # noqa: E402

GH = os.environ.get("WB_GH", "gh")
# The template's line for a repo with a remote: a CLAUDE.md that has it switches to pull requests.
PROCESS_MARK = "If the repository has an `origin` remote"


def _run(argv, cwd=None, env=None, timeout=60):
    try:
        p = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


def _git(root, *args):
    return _run(["git"] + list(args), cwd=root)


def repo_name(name):
    """A GitHub repository name for the space: letters, digits, '.', '_' and '-'."""
    n = re.sub(r"[^A-Za-z0-9._-]+", "-", name).strip("-.")
    return n or "space"


def _space(root):
    rows, err, _ = wb_doctor.spaces()
    if rows is None:
        return None, "spaces.toml doesn't read: %s" % err
    real = os.path.realpath(root)
    for r in rows:
        if os.path.realpath(r["root"]) == real:
            return r, ""
    return None, "%s isn't a space in spaces.toml" % root


def offerable(root):
    """Cheap, local, no network: whether the work screen offers publishing for this folder. True
    for a git repo's own top folder with a commit and no origin."""
    rc, top, _ = _git(root, "rev-parse", "--show-toplevel")
    if rc or os.path.realpath(top) != os.path.realpath(root):
        return False
    if not _git(root, "rev-parse", "--verify", "--quiet", "HEAD")[0] == 0:
        return False
    return _git(root, "remote", "get-url", "origin")[0] != 0


def _account(space):
    """(account, env for gh, why not). The space's gh_account when it sets one, with that account's
    token, so the repo is made where wb-ship will later push; else gh's active account."""
    env = dict(os.environ)
    want = space.get("gh_account") or ""
    if want:
        rc, tok, err = _run([GH, "auth", "token", "--user", want])
        if rc or not tok:
            return "", env, "gh has no login for %s, the space's gh_account (gh auth login, then try again)" % want
        env["GH_TOKEN"] = tok
        return want, env, ""
    # github.com only: logged in to an Enterprise host too, gh lists that host's account as well,
    # and the first one found would be the wrong owner.
    rc, out, err = _run([GH, "auth", "status", "--active", "--hostname", "github.com"])
    m = re.search(r"account (\S+) ", out + "\n" + err)
    if rc or not m:
        return "", env, "gh isn't logged in to GitHub (gh auth login, then try again)"
    return m.group(1), env, ""


def check(root):
    """What publishing root would do, or why it can't. A dict: ok, root, space, branch, account,
    repo (owner/name), process (its CLAUDE.md switches to pull requests), error."""
    res = {"ok": False, "root": root, "space": "", "branch": "", "account": "", "repo": "",
           "process": False, "error": ""}
    space, why = _space(root)
    if space is None:
        res["error"] = why
        return res
    res["space"] = space["label"]
    rc, top, _ = _git(root, "rev-parse", "--show-toplevel")
    if rc:
        res["error"] = "%s isn't a git repository (git init -b main, commit, then publish)" % root
        return res
    if os.path.realpath(top) != os.path.realpath(root):
        res["error"] = ("%s is inside the repository at %s; publish that repository itself, by hand "
                        "(gh repo create --private --source %s --push)" % (root, top, top))
        return res
    rc, url, _ = _git(root, "remote", "get-url", "origin")
    if rc == 0:
        res["error"] = "it is already published: origin is %s" % url
        return res
    if _git(root, "rev-parse", "--verify", "--quiet", "HEAD")[0]:
        res["error"] = "it has no commits yet; commit something first"
        return res
    rc, branch, _ = _git(root, "symbolic-ref", "--quiet", "--short", "HEAD")
    if rc or branch not in ("main", "master"):
        # GitHub's default branch is whatever is pushed first: never a task branch
        res["error"] = ("its folder is on %s, not main; switch it back (git -C %s switch main) "
                        "and try again" % (branch or "a detached HEAD", root))
        return res
    res["branch"] = branch
    acct, _, why = _account(space)
    if why:
        res["error"] = why
        return res
    res["account"] = acct
    res["repo"] = "%s/%s" % (acct, repo_name(space["label"]))
    try:
        with open(os.path.join(root, "CLAUDE.md"), encoding="utf-8") as f:
            res["process"] = PROCESS_MARK in f.read()
    except OSError:
        pass
    res["ok"] = True
    return res


def publish(root):
    """Make the private repo and push main. Never prompts: the caller has asked. Returns check()'s
    dict, with url (the repo's) when ok."""
    res = check(root)
    res["url"] = ""
    if not res["ok"]:
        return res
    space, _ = _space(root)
    _, env, why = _account(space)
    if why:
        res.update(ok=False, error=why)
        return res
    rc, out, err = _run([GH, "repo", "create", res["repo"], "--private", "--source", root,
                         "--remote", "origin", "--push"], cwd=root, env=env, timeout=300)
    if rc:
        msg = (err or out or "gh repo create failed").splitlines()[-1]
        if "already exists" in (err + out):
            msg = ("GitHub already has a repository called %s; rename or remove that one, or publish "
                   "by hand under another name" % res["repo"])
        res.update(ok=False, error=msg)
        # gh may have made the repo and then failed the push: say what's left, never undo off the Mac
        rc2, url, _ = _git(root, "remote", "get-url", "origin")
        if rc2 == 0:
            res["error"] += "; origin is set to %s, so finish with: git -C %s push -u origin %s" % (
                url, root, res["branch"])
        return res
    rc, url, _ = _git(root, "remote", "get-url", "origin")
    if rc:
        res.update(ok=False, error="gh said it made %s, but the folder has no origin remote" % res["repo"])
        return res
    res["url"] = re.sub(r"\.git$", "", url)
    return res


def describe(res):
    """The lines to show before asking."""
    lines = ["  a private GitHub repository %s, from %s" % (res["repo"], res["root"]),
             "  pushes %s (beads' config and hooks go too; the bead database stays on this Mac)" % res["branch"]]
    if res["process"]:
        lines.append("  then its sessions push their branch and open a pull request, instead of merging here")
    else:
        lines.append("  its CLAUDE.md has no workbench process section, so sessions won't change how they ship")
    return lines
