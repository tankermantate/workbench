"""The work screen's search, shared by wb-ui (which beads match, and the list's
highlights) and wb-backlog (the preview's highlights), so a highlight always
shows why a bead matched.

A word of 1-2 letters matches only whole or as a plural ("po": "PO", "POs"),
because as a prefix it matches half the backlog ("policy", "portal", "post").
A longer word matches from the start of a word ("fab": "fabric", "fabrics").
Case is ignored.

A query that is a bead's id, full ("wb-alz.6") or short ("alz.6"), finds that
bead: as words it would be the space's prefix and a digit, which half the
backlog matches. A short id that is also a word ("fix", "kvx") is searched as
the word too, so typing it never hides the beads the word is in.
"""
import re

HL, END = "\033[1;33m", "\033[0m"


def patterns(query):
    # "PO's" is "po", not "po" and "s": a lone "s" would match every possessive
    words = dict.fromkeys(w.split("'")[0] for w in re.findall(r"\w[\w']*", query.lower()))
    return [re.compile(r"\b" + re.escape(w) + (r"(?:e?s)?\b" if len(w) <= 2 else r"\w*"), re.I)
            for w in words]


def hits(pats, text):
    return sum(bool(p.search(text)) for p in pats)


def highlight(pats, text):
    if not pats:
        return text
    return re.compile("|".join(p.pattern for p in pats), re.I).sub(lambda m: HL + m.group(0) + END, text)


def short_id(bead_id):
    return bead_id.rsplit("-", 1)[-1]


def is_id(query, bead_id):
    q = query.strip().lower()
    return bool(q) and q in (bead_id.lower(), short_id(bead_id).lower())


def is_word(query):
    """Whether a query is one word, so searched as one even when it is an id;
    "alz.6" and "wb-alz" can only be ids."""
    return bool(re.fullmatch(r"\w+", query.strip()))
