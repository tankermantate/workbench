"""Which bead a Claude session serves: one small file per session, shared by the
session hooks (bin/wb-session-hook), wb-focus and the status line segment
(wb-statusline-bead). Spec: docs/specs/2026-10-21-session-bead-design.md

  $WB_STATE_DIR/sessions/<session_id>.json   (default ~/.cache/workbench)
  {"bead", "title", "root", "since", "done", "named", "epic"}   (epic: set at close-out when the bead has a parent)

The status line runs after every reply, so it reads this file and nothing
else; the title is cached here when a session is bound so it never needs bd.
"""
import datetime
import json
import os
import re
import shlex
import signal
import subprocess
import time

BD = os.environ.get("WB_BD", "bd")
READ_TIMEOUT = float(os.environ.get("WB_BD_TIMEOUT", "10"))  # a big store's bd show takes ~2s idle, more while claude starts
LIST_TIMEOUT = max(READ_TIMEOUT, 20)  # a whole store, closed beads too: a big one takes a few seconds
WRITE_TIMEOUT = float(os.environ.get("WB_BD_WRITE_TIMEOUT", "30"))
SAFE_ID = re.compile(r"[A-Za-z0-9-]{1,64}")
WORKTREE_RE = re.compile(r"worktree at ((?:/|~/)[^)\n]+)\)")  # the claim note's path; may contain spaces
# The claim's link also goes in the bead's metadata: a session that rewrites the notes
# (bd update --notes) drops the claim note, and with it end-session's and wb-tidy's way back.
WORKTREE_KEY = "wb_worktree"
TITLE_MAX = 40


def home_short(path):
    """PATH with the home folder written as ~, as claims record it: the login name in a full
    path is one of check-leaks' private words, and beads are text people share."""
    home = os.path.expanduser("~").rstrip("/")
    if home and (path == home or path.startswith(home + "/")):
        return "~" + path[len(home):]
    return path


def home_full(path):
    """The full path for a claim's PATH, which may start with ~/."""
    return os.path.expanduser(path) if path.startswith("~/") else path


def state_dir():
    return os.environ.get("WB_STATE_DIR") or os.path.expanduser("~/.cache/workbench")


def binding_path(sid):
    # the id comes from hook stdin or the environment; never let it pick the path
    if not isinstance(sid, str) or not SAFE_ID.fullmatch(sid):
        return None
    return os.path.join(state_dir(), "sessions", sid + ".json")


def load(sid):
    p = binding_path(sid)
    if not p:
        return None
    try:
        with open(p) as f:
            b = json.load(f)
    except (OSError, ValueError):
        return None
    return b if isinstance(b, dict) and b.get("bead") else None


def save(sid, binding):
    p = binding_path(sid)
    if not p:
        return
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p + ".part", "w") as f:  # write-then-rename: the status line may be reading it
        json.dump(binding, f, ensure_ascii=False)
    os.replace(p + ".part", p)


def clear(sid):
    p = binding_path(sid)
    if p and os.path.exists(p):
        os.remove(p)


def prune(days=30):
    d = os.path.join(state_dir(), "sessions")
    cutoff = time.time() - days * 86400
    try:
        names = os.listdir(d)
    except OSError:
        return
    for n in names:
        p = os.path.join(d, n)
        try:
            if os.path.getmtime(p) < cutoff:
                os.remove(p)
        except OSError:
            pass


def short(bead_id):
    return str(bead_id).rsplit("-", 1)[-1]


def run_bd(root, args, timeout):
    """(exit code, stdout), or (None, "") when bd is missing or hangs."""
    try:
        p = subprocess.Popen([BD] + args, cwd=root, text=True, stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                             start_new_session=True)
    except OSError:
        return None, ""
    try:
        out, _ = p.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        # the whole group, as wb-backlog does: a child holding the pipe would keep us waiting
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        return None, ""
    return p.returncode, out


def show(root, bead_id):
    rc, out = run_bd(root, ["show", bead_id, "--json"], READ_TIMEOUT)
    if rc != 0:
        return None
    start = re.search(r"^[\[{]", out, re.M)  # bd can print 'Warning: …' lines first
    if not start:
        return None
    try:
        data = json.loads(out[start.start():])
    except ValueError:
        return None
    if isinstance(data, list):
        data = data[0] if data else None
    return data if isinstance(data, dict) and data.get("id") else None


def list_json(out):
    """The list in bd's stdout, past any 'Warning: …' lines, or None."""
    start = re.search(r"^\[", out, re.M)
    if not start:
        return None
    try:
        data = json.loads(out[start.start():])
    except ValueError:
        return None
    return data if isinstance(data, list) else None


def all_beads(root, timeout):
    """{id: bead} for a whole store, or None when bd can't say in time. A read for a view: unlike
    `bd show`, `bd list` leaves .beads/last-touched alone, the target of a bare bd close."""
    rc, out = run_bd(root, ["list", "--all", "-n", "0", "--json"], timeout)
    data = list_json(out) if rc == 0 else None
    if data is None:
        return None
    return {b["id"]: b for b in data if isinstance(b, dict) and b.get("id")}


def store_root(root):
    """The folder holding ROOT's bead store: ROOT or a parent, up to the top of ROOT's git repo,
    or None. bd itself walks up (a space's root can be a subfolder of the repo that holds
    .beads), but a store above the repo, like ~/.beads, belongs to someone else. Outside any
    repo the walk stops below $HOME. A store is a .beads with bd's config.yaml or
    metadata.json, as in lib/session.sh: a .beads holding only old exports isn't."""
    home = os.path.abspath(os.path.expanduser("~"))
    d = os.path.abspath(root)
    while d != home or d == os.path.abspath(root):
        if any(os.path.isfile(os.path.join(d, ".beads", f)) for f in ("config.yaml", "metadata.json")):
            return d
        if os.path.exists(os.path.join(d, ".git")) or os.path.dirname(d) == d:
            return None
        d = os.path.dirname(d)
    return None


def section(b):
    """NOW / NEXT / -, from the wave labels, as in wb-backlog."""
    waves = [int(l[5:]) for l in (b.get("labels") or []) if re.fullmatch(r"wave:\d+", str(l))]
    return {1: "NOW", 2: "NEXT"}.get(min(waves) if waves else None, "-")


def ordered(beads):
    """The work screen's order (wb-backlog): NOW, NEXT, the rest; priority within each."""
    rank = {"NOW": 0, "NEXT": 1}
    prio = lambda b: b["priority"] if isinstance(b.get("priority"), int) else 9
    return sorted(beads, key=lambda b: (rank.get(section(b), 2), prio(b), str(b.get("id", ""))))


def deferred(b):
    """Put off: status deferred, or a defer date still ahead (bd ready leaves both out)."""
    if b.get("status") == "deferred":
        return True
    when = b.get("defer_until")
    if not when:
        return False
    try:
        t = datetime.datetime.fromisoformat(str(when).replace("Z", "+00:00"))
    except ValueError:
        return False
    if t.tzinfo is None:
        t = t.replace(tzinfo=datetime.timezone.utc)
    return t > datetime.datetime.now(datetime.timezone.utc)


def waits_on(b, beads):
    """b's blockers still open, across the whole store ({id: bead}, as all_beads gives it).
    One the store doesn't list is gone: not blocking."""
    return [d.get("depends_on_id") for d in b.get("dependencies") or []
            if isinstance(d, dict) and d.get("type") == "blocks"
            and d.get("depends_on_id") in beads and beads[d["depends_on_id"]].get("status") != "closed"]


def candidate(b):
    """Work someone could pick up, blocked or not."""
    return (b.get("status") in ("open", "blocked") and b.get("issue_type") != "epic"
            and "icebox" not in (b.get("labels") or []) and not deferred(b))


def ready(b, beads):
    """The one meaning of ready, for wb-next and the session hook's close-out alike, so their
    lists agree: open, not an epic, not in the icebox, not deferred, no blocker still open
    anywhere in the store."""
    return candidate(b) and b.get("status") == "open" and not waits_on(b, beads)


def actor(root):
    """Who bd records as the claimer, resolved as bd does: $BEADS_ACTOR, git user.name, $USER."""
    if os.environ.get("BEADS_ACTOR"):
        return os.environ["BEADS_ACTOR"]
    try:
        name = subprocess.run(["git", "-C", root, "config", "user.name"],
                              capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        name = ""
    return name or os.environ.get("USER", "")


def claimed_by_me(root, bead):
    """In progress and ours. A bead someone else holds is in progress too, and
    claiming it changed nothing (bd refuses, but `… 2>&1 | tail` hides that)."""
    who = bead.get("assignee")
    return bead.get("status") == "in_progress" and (not who or who == actor(root))


def bind(sid, bead, root):
    b = {"bead": bead["id"], "title": bead.get("title") or "", "root": root,
         "since": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
         "done": bead.get("status") == "closed", "named": None}
    save(sid, b)
    return b


def linked_worktree(bead):
    """The worktree the bead's metadata links it to, or None."""
    meta = bead.get("metadata")
    if isinstance(meta, str):  # in case a bd hands it back as a JSON string
        try:
            meta = json.loads(meta)
        except ValueError:
            meta = None
    w = meta.get(WORKTREE_KEY) if isinstance(meta, dict) else None
    return home_full(w) if isinstance(w, str) and w.startswith(("/", "~/")) else None


def worktree_of(bead):
    """The worktree the bead is claimed in, or None: its metadata link, else its last claim
    note (notes are appended to, so the last is current), for beads claimed before the link."""
    found = WORKTREE_RE.findall(bead.get("notes") or "")
    return linked_worktree(bead) or (home_full(found[-1]) if found else None)


def note_claim(root, bead, worktree):
    """Link the bead to this worktree as new-session does, when it isn't already: the claim
    note (when none names it) and the metadata link, so end-session (wb-backlog claimed) and
    wb-tidy find the bead the session is on. A bead with only the note gains the link."""
    if not worktree:
        return None
    want = os.path.realpath(worktree)
    linked = linked_worktree(bead)
    if linked and os.path.realpath(linked) == want:
        return None
    args = ["update", bead["id"]]
    if not any(os.path.realpath(home_full(w)) == want for w in WORKTREE_RE.findall(bead.get("notes") or "")):
        try:
            branch = subprocess.run(["git", "-C", worktree, "branch", "--show-current"],
                                    capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            branch = ""
        args += ["--append-notes", f"Branch: {branch or '?'} (worktree at {home_short(worktree)})"]
    args += ["--set-metadata", f"{WORKTREE_KEY}={home_short(worktree)}"]
    rc, _ = run_bd(root, args, WRITE_TIMEOUT)
    if rc != 0:
        return "bd timed out" if rc is None else f"bd exited {rc}"
    return None


def cut(title):
    return title if len(title) <= TITLE_MAX else title[:TITLE_MAX - 1] + "…"


def segment(stdin_json, env):
    sid = stdin_json.get("session_id") if isinstance(stdin_json, dict) else None
    if not binding_path(sid):
        return ""
    b = load(sid)
    if b and b.get("done"):
        return f"✓ {short(b['bead'])} done · close this session"
    if b:
        return f"◆ {short(b['bead'])} {cut(b.get('title') or '')}".rstrip()
    # WB_SPACE_ROOT is set only on the claude command workbench starts, and the
    # status line inherits it: that is what makes this a workbench session
    return "◇ no bead" if env.get("WB_SPACE_ROOT") else ""


def _segments(cmd):
    """The command split into simple commands, quotes respected: bd text inside
    a quoted description or an echo is one word, not a command."""
    lex = shlex.shlex(cmd, posix=True, punctuation_chars="();<>|&\n")
    lex.whitespace = " \t\r"  # newlines separate commands, so they are punctuation here
    lex.whitespace_split = True
    seg = []
    try:
        for tok in lex:
            if tok and set(tok) <= set("();<>|&\n"):
                if seg:
                    yield seg
                seg = []
            else:
                seg.append(tok)
    except ValueError:  # unbalanced quotes: nothing in it can be trusted
        return
    if seg:
        yield seg


# Commands that wait minutes (wb-ship waits for CI) block a session when Claude runs them in
# the foreground, and hit its 10-minute command ceiling. The pre-tool-use hook runs any Bash
# call that invokes one in the background instead. wb-ship always; a user adds their own
# long commands, one name per line, in background-commands next to spaces.toml.
BACKGROUND_ALWAYS = ("wb-ship",)


def background_file():
    cfg = os.environ.get("WORKBENCH_CONFIG") or os.path.expanduser("~/.config/workbench/spaces.toml")
    return os.path.join(os.path.dirname(cfg), "background-commands")


def background_names():
    names = set(BACKGROUND_ALWAYS)
    try:
        with open(background_file()) as f:
            for line in f:
                line = line.split("#", 1)[0].strip()
                if line and "/" not in line and not line.startswith("-"):
                    names.add(line)
    except OSError:
        pass
    return names


def invokes(cmd, names):
    """The first of names that a Bash command line runs as a command (not as text in an echo,
    a grep or a quoted argument), or None."""
    for seg in _segments(cmd or ""):
        while seg and re.fullmatch(r"\w+=.*", seg[0]):  # FOO=1 wb-ship
            seg = seg[1:]
        if seg and os.path.basename(seg[0]) in names:
            return os.path.basename(seg[0])
    return None


def close_templates(root):
    """The space's own close command (close_cmd) as words, in a list ([] without one): a script
    that runs bd close itself, so a Bash line running it is a close too."""
    import wb_space  # here, not at the top: only a line naming the session's bead needs it
    real = os.path.realpath(root or "")
    for r, c in wb_space.close_cmds().items():
        if os.path.realpath(r) == real:
            try:
                words = shlex.split(c)
            except ValueError:
                return []
            # a bd template is plain bd parsing's, which keeps every id
            return [words] if "{id}" in words and words[0] != "{id}" and os.path.basename(words[0]) != "bd" else []
    return []


def _closes(seg, template):
    """The bead id a command (as words) closes by the template, or None. The id is the word where
    the template has {id}; each word before it must match, by name for a path (./scripts/x is
    scripts/x), with any word holding {pr} matching anything."""
    k = template.index("{id}")
    if len(seg) <= k or seg[k].startswith("-"):
        return None
    for want, got in zip(template[:k], seg[:k]):
        if "{pr}" in want:
            continue
        if want != got and not ("/" in want + got and os.path.basename(want) == os.path.basename(got)):
            return None
    return seg[k]


def parse(cmd, closers=()):
    """[("claim", ids) | ("close", ids) | ("reopen", ids) | ("create-claim", [])] for each bd
    command in a Bash command line that claims, closes, reopens or creates-and-claims. closers:
    the space's close command templates (close_templates); a command matching one closes the
    bead where the template has {id}."""
    found = []
    for seg in _segments(cmd or ""):
        while seg and re.fullmatch(r"\w+=.*", seg[0]):  # FOO=1 bd …
            seg = seg[1:]
        # a bd line is the bd parsing's below, which keeps every id
        bead = None if not seg or os.path.basename(seg[0]) == "bd" else next(
            (i for i in (_closes(seg, t) for t in closers) if i), None)
        if bead:
            found.append(("close", [bead]))
            continue
        if len(seg) < 2 or not (seg[0] == "bd" or seg[0].endswith("/bd")):
            continue
        verb, rest = seg[1], seg[2:]
        ids = []
        for t in rest:
            if t.startswith("-"):
                break
            ids.append(t)
        flags = rest[len(ids):]
        claims = "--claim" in flags or "--status=in_progress" in flags or any(
            a in ("--status", "-s") and b == "in_progress" for a, b in zip(flags, flags[1:]))
        if verb == "update" and ids and claims:
            found.append(("claim", ids))
        elif verb in ("close", "reopen") and ids:
            found.append((verb, ids))
        elif verb == "create" and "--claim" in flags:
            found.append(("create-claim", []))
    return found
