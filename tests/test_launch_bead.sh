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
d = json.load(open(sys.argv[1])); d["acme"] = [sys.argv[2]]; json.dump(d, open(sys.argv[1], "w"))
PY
assert_eq "locate: a stale remembered store falls back" "$(loc acme-a1)" "1	open	-"
# two stores with one prefix (two clones of a repo): remembered or not, it refuses, never picks one
cp "$WORKBENCH_CONFIG" "$T/spaces.toml.one"
mkstore "$T/twin"; cp "$REPO/tests/fixtures/waves.json" "$T/twin/.beads/fake.json"
printf '\n[[space]]\nname = "Twin"\nroot = "%s"\nbeads = true\n' "$T/twin" >> "$WORKBENCH_CONFIG"
"$REPO/bin/wb-spaces" > "$T/spaces.tsv"
out="$(loc acme-a1)"; rc=$?
assert_eq "locate: two stores with the bead exit 1" "$rc" "1"
assert_contains "locate: ... and name both" "$out" "more than one space has a bead acme-a1 (Acme, Twin)"
"$REPO/bin/wb-backlog" summary "$T/acme" >/dev/null; "$REPO/bin/wb-backlog" summary "$T/twin" >/dev/null
: > "$T/bd.log"
out="$(loc acme-a1)"; rc=$?
assert_eq "locate: ... remembered, it still refuses" "$rc" "1"
assert_eq "locate: ... asking just the two" "$(grep -c '^show' "$T/bd.log")" "2"
mv "$T/spaces.toml.one" "$WORKBENCH_CONFIG"; rm -rf "$T/twin"
"$REPO/bin/wb-spaces" > "$T/spaces.tsv"

# screen 1's counts read every store, so they teach the cache each store's prefix
rm -f "$T/cache/workbench/bead-prefixes.json"
"$REPO/bin/wb-backlog" summary "$T/side/beta" >/dev/null
assert_contains "summary: a store read remembers its prefix" "$(cat "$T/cache/workbench/bead-prefixes.json" 2>&1)" "\"bee\": [\"$(cd "$T/side/beta" && pwd -P)\"]"
# an empty store, or one bd can't read, has no bead to find: once read, a lookup skips it
mkstore "$T/empty" "$T/broken"; echo '[]' > "$T/empty/.beads/fake.json"; : > "$T/broken/.beads/fake-missing"
"$REPO/bin/wb-backlog" summary "$T/empty" >/dev/null; "$REPO/bin/wb-backlog" summary "$T/broken" >/dev/null
assert_contains "summary: an empty or unreadable store is remembered with no prefix" \
  "$(cat "$T/cache/workbench/bead-prefixes.json")" "\"\": [\"$(cd "$T/empty" && pwd -P)\", \"$(cd "$T/broken" && pwd -P)\"]"
# screen 1 reads its stores in parallel: each keeps its entry
for i in 1 2 3 4 5 6; do mkstore "$T/par$i"; printf '[{"id":"p%s-1","title":"x","status":"open"}]' $i > "$T/par$i/.beads/fake.json"; done
for i in 1 2 3 4 5 6; do "$REPO/bin/wb-backlog" summary "$T/par$i" >/dev/null & done; wait
assert_eq "summary: parallel reads lose no prefix" \
  "$(python3 -c 'import json,sys; print(sum(k.startswith("p") for k in json.load(open(sys.argv[1]))))' "$T/cache/workbench/bead-prefixes.json")" "6"

# WB_PREFIX_CACHE=off: no cache read or written (how every other suite runs)
"$REPO/bin/wb-backlog" summary "$T/side/beta" >/dev/null
(cd "$T" && WB_PREFIX_CACHE=off "$REPO/bin/wb-backlog" summary "$T/side/beta" >/dev/null)
assert_eq "WB_PREFIX_CACHE=off writes no file" "$(ls "$T" | grep -c '^off')" "0"
assert_eq "WB_PREFIX_CACHE=off: locate still works" "$(WB_PREFIX_CACHE=off loc bee-2)" "2	open	-"

# ---- launch <bead-id>
L() { (cd "$T/start" && zsh -f -c "source '$REPO/shell/workbench.zsh'; launch $1; print \"AFTER rc=\$? PWD=\$PWD\"" 2>&1 </dev/null); }
: > "$T/bd.log"
out="$(L acme-a2)"
assert_eq "launch id: the bead goes through new-session" "$(tail -1 "$T/ns.log")" "acme-a2 --space acme --no-launch"
assert_contains "launch id: Claude starts on it in the worktree" "$out" "DRY-RUN: cd $T/wt/proj && env CLAUDE_CONFIG_DIR=$T/cfg"
assert_contains "launch id: ... with the bead's opening prompt" "$out" "WB_BEAD=acme-a2"
assert_not_contains "launch id: no space's beads are counted" "$(cat "$T/bd.log")" "list"
# new-session carried on in an open PR's worktree (wb-1dr): its conversation goes on, or a fresh start
out="$(FAKE_NS_RESUME=1 L acme-a2)"
assert_contains "launch id, resumed, no conversation: the bead's prompt" "$out" "WB_BEAD=acme-a2"
assert_not_contains "launch id, resumed, no conversation: no --continue" "$out" "--continue"
conv="$T/cfg/projects/$(cd "$T/wt/proj" && pwd -P | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$conv"; : > "$conv/s.jsonl"
out="$(FAKE_NS_RESUME=1 L acme-a2)"
assert_contains "launch id, resumed with a conversation: --continue" "$out" "--continue"
assert_contains "launch id, resumed with a conversation: says so" "$out" "carrying on its conversation"
out="$(L acme-a2)"
assert_not_contains "launch id, a new worktree: never --continue" "$out" "--continue"
rm -rf "$conv"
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
