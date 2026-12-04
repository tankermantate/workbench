#!/usr/bin/env bash
# launch <bead-id> (wb-alz.1): straight into a session on a known bead, no screens, no counts.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
unset FAKE_BD_DIR   # fake bd reads each store's .beads/fake.json
export WORKBENCH_DRY_RUN=1 FAKE_NS_LOG="$T/ns.log" FAKE_NS_DIR="$T/wt/proj" XDG_STATE_HOME="$T/state"
export WORKBENCH_CONFIG="$T/spaces.toml" WB_STATE_DIR="$T/wbstate" WB_PREFIX_CACHE="$T/cache/workbench/bead-prefixes.json"
export WB_GROOM_DIR="$T/groom" WB_PLANS_DIR="$T/plans" FAKE_BD_LOG="$T/bd.log" WB_NO_FZF=1   # a launch that falls through to the screens ends, not hangs
mkstore "$T/acme" "$T/side/beta"; mkdir -p "$T/side/gamma" "$T/start" "$T/wt/proj"
cp "$REPO/tests/fixtures/waves.json" "$T/acme/.beads/fake.json"
cp "$REPO/tests/fixtures/plain.json" "$T/side/beta/.beads/fake.json"
cat > "$WORKBENCH_CONFIG" <<EOF
[[space]]
name = "Acme"
root = "$T/acme"
beads = true
worktrees = true
session_cmd = "$REPO/tests/fake/new-session"
space_key = "acme"
claude_config = "$T/cfg"

[[space]]
name = "Side"
glob = "$T/side/*"
EOF
"$REPO/bin/wb-spaces" > "$T/spaces.tsv"
loc() { "$REPO/bin/wb-backlog" locate "$T/spaces.tsv" "$@" 2>&1; }

# ---- wb-backlog locate: the space row (1-based), the bead's status and its claimed worktree
assert_eq "locate: an open bead" "$(loc acme-a2)" "1	open	-"
assert_eq "locate: a glob space's bead" "$(loc bee-2)" "2	open	-"
assert_eq "locate: a claim brings its worktree" "$(loc acme-c2)" "1	in_progress	/tmp/wb-fixture-wt/acme-x"
assert_eq "locate: a closed bead says so" "$(loc acme-z1)" "1	closed	-"
out="$(loc nope-9)"; rc=$?
assert_eq "locate: an id no space has exits 1" "$rc" "1"
assert_contains "locate: ... and says so" "$out" "no space has a bead nope-9"
out="$(loc a2)"; rc=$?
assert_eq "locate: a short id exits 2" "$rc" "2"
assert_contains "locate: ... and asks for the full one" "$out" "not a full bead id"
assert_eq "locate: a '[warn] …' line before bd's JSON is skipped" "$(FAKE_BD_WARN=bracket loc acme-a2)" "1	open	-"
# a known prefix asks its own store first: one bd call, not one per space
: > "$T/bd.log"
loc acme-a1 >/dev/null
assert_eq "locate: a remembered prefix is one bd call" "$(wc -l < "$T/bd.log" | tr -d ' ')" "1"
# a remembered store that no longer has the bead falls back to asking every store
python3 - "$T/cache/workbench/bead-prefixes.json" "$T/side/beta" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["acme"] = sys.argv[2]; json.dump(d, open(sys.argv[1], "w"))
PY
assert_eq "locate: a stale remembered store falls back" "$(loc acme-a1)" "1	open	-"

# screen 1's counts read every store, so they teach the cache each store's prefix
rm -f "$T/cache/workbench/bead-prefixes.json"
"$REPO/bin/wb-backlog" summary "$T/side/beta" >/dev/null
assert_contains "summary: a store read remembers its prefix" "$(cat "$T/cache/workbench/bead-prefixes.json" 2>&1)" "\"bee\": \"$(cd "$T/side/beta" && pwd -P)\""

# ---- launch <bead-id>
L() { (cd "$T/start" && zsh -f -c "source '$REPO/shell/workbench.zsh'; launch $1; print \"AFTER rc=\$? PWD=\$PWD\"" 2>&1 </dev/null); }
: > "$T/bd.log"
out="$(L acme-a2)"
assert_eq "launch id: the bead goes through new-session" "$(tail -1 "$T/ns.log")" "acme-a2 --space acme --no-launch"
assert_contains "launch id: Claude starts on it in the worktree" "$out" "DRY-RUN: cd $T/wt/proj && env CLAUDE_CONFIG_DIR=$T/cfg"
assert_contains "launch id: ... with the bead's opening prompt" "$out" "WB_BEAD=acme-a2"
assert_not_contains "launch id: no space's beads are counted" "$(cat "$T/bd.log")" "list"
out="$(L bee-1)"
assert_contains "launch id: a plain space starts in its root" "$out" "DRY-RUN: cd $T/side/beta && env -u CLAUDE_CONFIG_DIR"
out="$(L acme-c2)"
assert_contains "launch id: a claim goes the claimed way (here, stale)" "$out" "acme-c2 is a stale claim"
assert_not_contains "launch id: ... with no screen to go back to" "$out" "go back"
: > "$T/ns.log"
out="$(L acme-z1)"
assert_contains "launch id: a closed bead refuses" "$out" "acme-z1 is closed"
assert_not_contains "launch id: ... and starts nothing" "$out" "DRY-RUN"
assert_contains "launch id: ... at a normal prompt" "$out" "AFTER rc=0"
assert_eq "launch id: ... and makes no worktree" "$(cat "$T/ns.log")" ""
out="$(L nope-9)"
assert_contains "launch id: an unknown id refuses" "$out" "no space has a bead nope-9"
assert_not_contains "launch id: ... and starts nothing" "$out" "DRY-RUN"
out="$(L a2)"
assert_contains "launch id: a short id asks for the full one" "$out" "not a full bead id"
assert_not_contains "launch id: ... and starts nothing" "$out" "DRY-RUN"

finish
