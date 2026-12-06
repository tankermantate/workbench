#!/usr/bin/env bash
# wb-next (wb-alz.3): the ready beads after a bead closes, its epic's first, each by full id to open.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
unset FAKE_BD_DIR WORKBENCH_DRY_RUN FAKE_BD_HIDE_CLOSED CLAUDE_CODE_SESSION_ID WB_BEAD
export WB_STATE_DIR="$T/state" WB_SPACE_ROOT="$T/acme"
S="$T/acme"; mkstore "$S"
cat > "$S/.beads/fake.json" <<'EOF'
[
  {"id": "acme-ep", "title": "Invoice sync", "status": "open", "issue_type": "epic", "priority": 1},
  {"id": "acme-ep.1", "title": "Just closed", "status": "closed", "parent": "acme-ep", "priority": 1},
  {"id": "acme-ep.2", "title": "Done before", "status": "closed", "parent": "acme-ep", "priority": 2},
  {"id": "acme-ep.3", "title": "Flag invoices with no PO", "status": "open", "parent": "acme-ep", "priority": 1},
  {"id": "acme-ep.4", "title": "Match by supplier ref", "status": "open", "parent": "acme-ep", "priority": 3, "labels": ["wave:1"]},
  {"id": "acme-ep.5", "title": "Waits on ep.3", "status": "open", "parent": "acme-ep", "priority": 0,
   "dependencies": [{"issue_id": "acme-ep.5", "depends_on_id": "acme-ep.3", "type": "blocks"}]},
  {"id": "acme-ep.6", "title": "Someone has it", "status": "in_progress", "parent": "acme-ep", "priority": 1},
  {"id": "acme-ep.7", "title": "Shelved", "status": "open", "parent": "acme-ep", "priority": 0, "labels": ["icebox"]},
  {"id": "acme-ep.8", "title": "Blocker long closed", "status": "open", "parent": "acme-ep", "priority": 2,
   "dependencies": [{"issue_id": "acme-ep.8", "depends_on_id": "acme-ep.2", "type": "blocks"}]},
  {"id": "acme-o1", "title": "Other ready work", "status": "open", "priority": 2},
  {"id": "acme-o2", "title": "Other urgent work", "status": "open", "priority": 0},
  {"id": "acme-o3", "title": "Blocked elsewhere", "status": "blocked", "priority": 0},
  {"id": "acme-o4", "title": "Waits outside", "status": "open", "priority": 0,
   "dependencies": [{"issue_id": "acme-o4", "depends_on_id": "acme-o1", "type": "blocks"}]},
  {"id": "acme-o5", "title": "Put off", "status": "deferred", "priority": 0},
  {"id": "acme-o6", "title": "Later on", "status": "open", "priority": 0, "defer_until": "2999-01-01T00:00:00Z"},
  {"id": "acme-ep2", "title": "Another epic", "status": "open", "issue_type": "epic", "priority": 0},
  {"id": "acme-x1", "title": "Closed elsewhere", "status": "closed", "priority": 0}
]
EOF
N="$REPO/bin/wb-next"

out="$("$N" acme-ep.1 2>&1)"; rc=$?
assert_eq "a closed bead in an epic: exit 0" "$rc" "0"
assert_eq "the epic's ready beads first, then the space's, each by full id" "$out" \
"Next in epic acme-ep: Invoice sync (2 of 8 done)
  acme-ep.4  NOW P3  Match by supplier ref
  acme-ep.3  P1  Flag invoices with no PO
  acme-ep.8  P2  Blocker long closed
  waiting:   acme-ep.5  P0  Waits on ep.3 (on acme-ep.3)
  in another session:  acme-ep.6  Someone has it
Ready elsewhere in this space:
  acme-o2  P0  Other urgent work
  acme-o1  P2  Other ready work
To start one in a new tab, say \"open <id>\" (that runs wb-open <id>)."
assert_not_contains "an icebox bead is not offered" "$out" "acme-ep.7"
assert_not_contains "an epic is not offered" "$out" "acme-ep2"
assert_not_contains "a blocked bead outside the epic is left out" "$out" "acme-o3"
assert_not_contains "a bead waiting outside the epic is left out" "$out" "acme-o4"
assert_not_contains "a deferred bead is left out" "$out" "acme-o5"
assert_not_contains "a bead deferred to later is left out" "$out" "acme-o6"
assert_not_contains "a closed bead is left out" "$out" "acme-x1"

out="$("$N" acme-ep.3 2>&1)"
assert_not_contains "a bead still open is not offered as its own next" "$out" "  acme-ep.3  P1"
assert_contains "... though the rest of its epic is" "$out" "  acme-ep.4  NOW P3"

# the bead from the session it runs in: its binding, as wb-focus reads it
mkdir -p "$T/state/sessions"
printf '%s' '{"bead":"acme-ep.1","title":"Just closed","root":"'"$S"'","since":"x","done":true,"named":null}' > "$T/state/sessions/s1.json"
out="$(cd /; env -u WB_SPACE_ROOT CLAUDE_CODE_SESSION_ID=s1 "$N" 2>&1)"
assert_contains "no id: the session's bead, and its space's root" "$out" "Next in epic acme-ep: Invoice sync"
out="$(cd "$S" && WB_BEAD=acme-ep.1 "$N" 2>&1)"
assert_contains "no session: WB_BEAD, the launcher's bead" "$out" "Next in epic acme-ep"

# a bead with no epic, or none at all: the space's ready beads
out="$("$N" acme-o1 2>&1)"
assert_eq "no epic: only the space's ready beads, not the bead itself" "$out" \
"Ready in this space:
  acme-ep.4  NOW P3  Match by supplier ref
  acme-o2  P0  Other urgent work
  acme-ep.3  P1  Flag invoices with no PO
  acme-ep.8  P2  Blocker long closed
To start one in a new tab, say \"open <id>\" (that runs wb-open <id>)."
out="$(cd "$S" && "$N" 2>&1)"
assert_contains "no bead at all: the space's ready beads" "$out" "Ready in this space:"
assert_contains "... including every ready one" "$out" "acme-o1  P2  Other ready work"

# many: the space list is cut, and says how to see the rest
python3 - "$S/.beads/fake.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d += [{"id": f"acme-m{i}", "title": f"More {i}", "status": "open", "priority": 4} for i in range(9)]
json.dump(d, open(sys.argv[1], "w"))
PY
out="$("$N" acme-ep.1 2>&1)"
assert_contains "a long space list is cut" "$out" "  + 6 more: bd ready"
assert_not_contains "... after the first five" "$out" "acme-m3"

# epic all done but this: says so
cat > "$S/.beads/fake.json" <<'EOF'
[
  {"id": "acme-ep", "title": "Epic: Small", "status": "open", "issue_type": "epic"},
  {"id": "acme-ep.1", "title": "Last one", "status": "closed", "parent": "acme-ep"}
]
EOF
out="$("$N" acme-ep.1 2>&1)"
assert_contains "the epic's last bead: the epic looks finished" "$out" "Next in epic acme-ep: Small (1 of 1 done): the epic looks finished; close it with bd close acme-ep"
assert_contains "nothing ready in the space: says so" "$out" "Nothing else ready in this space."
assert_not_contains "... and offers nothing to open" "$out" "open <id>"

# refusals
out="$("$N" acme-nope 2>&1)"; rc=$?
assert_eq "an unknown bead: exit 1" "$rc" "1"
assert_contains "... says so" "$out" "no bead acme-nope"
echo '[[' > "$S/.beads/fake.json"
out="$("$N" acme-ep.1 2>&1)"; rc=$?
assert_eq "bd unreadable: exit 1" "$rc" "1"
assert_contains "... says so" "$out" "couldn't read the beads"
out="$("$N" a b 2>&1)"; rc=$?
assert_eq "two args: usage, exit 2" "$rc" "2"
assert_contains "--help prints usage" "$("$N" --help)" "wb-next [<bead-id>]"

finish
