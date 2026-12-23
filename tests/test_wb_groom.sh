#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
WG="$REPO/bin/wb-groom"; FX="$REPO/tests/fixtures/groom"
mkstore "$T/store"; cp "$FX/beads.json" "$T/store/.beads/fake.json"
export WB_TODAY=2026-10-23
RUN="$T/run"; mkdir -p "$RUN"
# ops JSON: print the CLI's stdout for a decisions.json given as $1 (default: the plan fixture)
ops() { printf '%s' "$1" > "$RUN/decisions.json"; "$WG" ops "$RUN" "$T/store" --plan "${2:-$FX/plan}" 2>"$T/err"; }

# --- the plan ---
PL="$REPO/lib"
py() { PYTHONPATH="$PL" python3 -c "import datetime, wb_groom as g; $1"; }
assert_eq "plan: date, sizes and protected labels" \
  "$(py "p = g.read_plan('$FX/plan'); print(p.goals_date, p.now_size, p.next_size, sorted(p.protected_labels))")" \
  "2026-10-10 2 2 ['customer', 'ws:money']"
mkdir -p "$T/p2"; printf 'no date here\n' > "$T/p2/goals.md"
assert_eq "plan: defaults for sizes; no date is missing" \
  "$(py "p = g.read_plan('$T/p2'); d = datetime.date(2026,10,23); print(p.now_size, p.next_size, g.plan_state(p, d))")" "5 8 missing"
assert_eq "plan: no directory is None, state missing" \
  "$(py "d = datetime.date(2026,10,23); print(g.read_plan('$T/none'), g.plan_state(None, d))")" "None missing"
assert_eq "plan_state: ok, due (30), stale (46)" \
  "$(py "p = g.read_plan('$FX/plan'); print(*(g.plan_state(p, datetime.date(2026,10,10) + datetime.timedelta(days=n)) for n in (29, 30, 45, 46)))")" \
  "ok due due stale"
assert_eq "load_plan reads WB_PLANS_DIR/<space>" \
  "$(WB_PLANS_DIR="$T/plans" py "import os; os.makedirs('$T/plans', exist_ok=True); print(g.load_plan('acme'))"; mkdir -p "$T/plans"; cp -R "$FX/plan" "$T/plans/acme"; WB_PLANS_DIR="$T/plans" py "print(g.load_plan('acme').now_size)")" "None
2"

# --- is_protected ---
assert_eq "protected: by label even when the judge says no" \
  "$(py "p = g.read_plan('$FX/plan'); print(g.is_protected({'labels': ['ws:money']}, False, p))")" "True"
assert_eq "protected: judge unsure" \
  "$(py "p = g.read_plan('$FX/plan'); print(g.is_protected({'labels': []}, None, p))")" "True"
assert_eq "protected: judge says true" \
  "$(py "print(g.is_protected({'labels': []}, True, None))")" "True"
assert_eq "unprotected only when the judge says false and no label" \
  "$(py "p = g.read_plan('$FX/plan'); print(g.is_protected({'labels': ['x']}, False, p))")" "False"

# --- sprint ---
out="$(ops '{"sprint":{"now":[{"id":"acme-1","why":"g1"},{"id":"acme-7","why":"money"},{"id":"acme-9","why":"x"},{"id":"acme-3","why":"x"},{"id":"acme-99","why":"x"}],
 "next":[{"id":"acme-8","why":"later"},{"id":"acme-6","why":"same"}],
 "leaving":[{"id":"acme-4","why":"no goal","protected":false},{"id":"acme-5","why":"later"}]}}')"; rc=$?
assert_eq "ops exits 0" "$rc" "0"
assert_contains "sprint: add an unprotected bead to NOW" "$out" $'acme-1\twave\twave:1\tNOW: g1'
assert_contains "sprint: a protected bead moving NEXT to NOW is applied" "$out" $'acme-7\twave\twave:1\t'
ops_only() { printf '%s\n' "$1" | grep -v '^proposal\|^dropped'; }
assert_contains "sprint: leaving with protected:false is an unwave op, with the leaving why" "$(ops_only "$out")" $'acme-4\tunwave\twave:1\tno goal'
assert_contains "sprint: unwave of a protected bead is a proposal" "$out" $'proposal\tacme-5\tunwave\twave:1\t'
assert_not_contains "sprint: ... and not an op" "$(ops_only "$out")" $'acme-5\tunwave'
assert_contains "sprint: protected NOW to NEXT is a proposal" "$out" $'proposal\tacme-8\twave\twave:2\tlater\tprotected'
assert_not_contains "sprint: already in the named wave: no op" "$out" "acme-6"$'\twave'
assert_contains "sprint: past size is dropped" "$out" $'dropped\tacme-9: over size'
assert_contains "sprint: claimed is dropped" "$out" $'dropped\tacme-3: claimed'
assert_contains "sprint: unknown id is dropped" "$out" $'dropped\tacme-99: unknown id'
out2="$(ops '{"sprint":{"now":[],"leaving":[{"id":"acme-4","why":"w"}]},"changes":[{"id":"acme-4","kind":"priority","to":"3","why":"p","protected":null}]}')"
assert_contains "sprint: a leaving bead the judge called unsure is a proposal" "$out2" $'proposal\tacme-4\tunwave'
out2="$(ops '{"sprint":{"now":[]}}')"
assert_not_contains "sprint: a wave bead named in none of now, next, leaving is not unwaved (not judged)" "$out2" $'acme-4\tunwave'
assert_not_contains "sprint: ... nor proposed for removal" "$out2" $'proposal\tacme-4'
assert_contains "sprint: ... it keeps its wave and says not judged" "$out2" $'dropped\tacme-4: not judged (named in none of now, next, leaving); keeps wave:1'
assert_contains "sprint: ... a protected one too" "$out2" $'dropped\tacme-5: not judged (named in none of now, next, leaving); keeps wave:1'
assert_not_contains "sprint: no bare 'left the sprint'" "$out2" "left the sprint"
out2="$(ops '{"sprint":{"now":[],"leaving":[{"id":"acme-4","why":"no goal"}]}}')"
assert_contains "sprint: leaving with no verdict at all is a proposal, with its why" "$out2" $'proposal\tacme-4\tunwave\twave:1\tno goal\tprotected'
assert_not_contains "sprint: ... not an op" "$(ops_only "$out2")" "acme-4"
out2="$(ops '{"sprint":{"now":[],"leaving":[{"id":"acme-4","why":"","protected":false}]}}')"
assert_contains "sprint: a leaving bead with an empty why says the judge gave none" "$out2" $'acme-4\tunwave\twave:1\tleaves the sprint (the judge gave no why)'
out2="$(ops '{"sprint":{"now":[],"leaving":[{"id":"acme-4","why":"w","protected":false}]},"changes":[{"id":"acme-4","kind":"bogus","protected":false},{"id":"acme-4","kind":"priority","to":"3","why":"p","protected":true}]}')"
assert_contains "sprint: a protected:true change vetoes the leaving verdict" "$out2" $'proposal\tacme-4\tunwave'
out2="$(ops '{"sprint":{"now":[],"leaving":[{"id":"acme-4","why":"w"}]},"changes":[{"id":"acme-4","kind":"bogus","protected":false}]}')"
assert_contains "sprint: a verdict from an invalid change does not count" "$out2" $'proposal\tacme-4\tunwave'
out2="$(ops '{"sprint":{"next":[{"id":"acme-4","why":"slip","protected":false}]}}')"
assert_contains "sprint: NOW to NEXT with protected:false is applied" "$(ops_only "$out2")" $'acme-4\twave\twave:2\tNEXT: slip'
out2="$(ops '{"sprint":{"next":[{"id":"acme-4","why":"slip"}]}}')"
assert_contains "sprint: NOW to NEXT with no verdict is a proposal" "$out2" $'proposal\tacme-4\twave\twave:2\tslip\tprotected'
out2="$(ops '{"sprint":{"now":[{"id":"acme-3","why":"x"},{"id":"acme-1","why":"a"},{"id":"acme-9","why":"b"}]}}')"
assert_contains "sprint: a claimed bead doesn't use up a NOW slot (1)" "$(ops_only "$out2")" $'acme-1\twave'
assert_contains "sprint: a claimed bead doesn't use up a NOW slot (2)" "$(ops_only "$out2")" $'acme-9\twave'
assert_not_contains "sprint: ... so nothing is over size" "$out2" "over size"
out2="$(ops '{"sprint":{"now":[{"id":"acme-1","why":"a","protected":"yes"}],"next":[{"id":"acme-6","why":"n"}]}}')"
assert_contains "sprint: wrong-typed protected drops that section" "$out2" $'dropped\tsprint.now: bad field now'
out2="$(ops '{"sprint":{"leaving":"acme-4"}}')"
assert_contains "sprint: wrong-typed leaving is dropped" "$out2" $'dropped\tsprint.leaving: bad field leaving'
out2="$(ops '{"changes":[{"id":"acme-1","kind":["icebox"],"why":"c"},{"id":"acme-10","kind":{"a":1}},{"id":"acme-9","kind":"priority","to":"1","why":"p"}]}')"; rc=$?
assert_eq "unhashable kind: exit 0" "$rc" "0"
assert_contains "unhashable kind: dropped" "$out2" $'dropped\tacme-1: bad field kind'
assert_contains "unhashable kind: the rest is kept" "$out2" $'proposal\tacme-9\tpriority'
assert_not_contains "sprint: a claimed bead's wave is never unwaved" "$out" $'acme-3\tunwave'

# --- changes ---
out="$(ops '{"changes":[
 {"id":"acme-10","kind":"icebox","why":"no goal","protected":false},
 {"id":"acme-11","kind":"icebox","why":"unsure","protected":null},
 {"id":"acme-2","kind":"icebox","why":"label wins","protected":false},
 {"id":"acme-9","kind":"priority","to":"1","why":"p","protected":false},
 {"id":"acme-1","kind":"close","why":"c","protected":false},
 {"id":"acme-12","kind":"icebox","why":"again","protected":false},
 {"id":"acme-3","kind":"icebox","why":"c","protected":false},
 {"id":"acme-1","kind":"frobnicate","why":"c"},
 {"id":"acme-1","kind":"icebox","why":"c","protected":"no"}]}')"
assert_contains "icebox: unprotected is applied" "$out" $'acme-10\ticebox\ticebox\tno goal'
assert_contains "icebox: judge unsure is a proposal" "$out" $'proposal\tacme-11\ticebox\t\tunsure\tprotected'
assert_contains "icebox: protected label is a proposal" "$out" $'proposal\tacme-2\ticebox\t\tlabel wins\tprotected'
assert_not_contains "icebox: protected is not an op" "$out" $'acme-2\ticebox\ticebox'
assert_contains "priority is always a proposal" "$out" $'proposal\tacme-9\tpriority\t1\tp\talways proposed'
assert_contains "close is always a proposal, even unprotected" "$out" $'proposal\tacme-1\tclose\t'
assert_not_contains "icebox of an iceboxed bead: nothing" "$out" "acme-12"
assert_contains "claimed: any change is dropped" "$out" $'dropped\tacme-3: claimed'
assert_contains "bad kind is dropped" "$out" $'dropped\tacme-1: bad field kind'
assert_contains "wrong-typed protected is dropped" "$out" $'dropped\tacme-1: bad field protected'

# --- attention ---
out="$(ops '{"attention":{"add":[{"id":"acme-9","why":"due in 5 days"},{"id":"acme-13","why":"already"}],"remove":[{"id":"acme-13","why":"done"},{"id":"acme-1","why":"never had it"}]}}')"
assert_contains "attention add is an op" "$out" $'acme-9\tattention\tattention\tdue in 5 days'
assert_contains "attention remove is an op" "$out" $'acme-13\tunattention\tattention\tdone'
assert_not_contains "attention add on a flagged bead: no op" "$out" $'acme-13\tattention'
assert_not_contains "attention remove on an unflagged bead: no op" "$out" "acme-1"$'\t'
# a stale claim on something due must still reach start-here: attention is the one thing
# grooming may change on a claimed bead
out="$(ops '{"attention":{"add":[{"id":"acme-3","why":"stale claim · due Nov 2"}]},"changes":[{"id":"acme-3","kind":"icebox","why":"x","protected":false}]}')"
assert_contains "attention add on a claimed bead is an op" "$out" $'acme-3\tattention\tattention\tstale claim · due Nov 2'
assert_contains "... but any other change to it is still dropped" "$out" $'dropped\tacme-3: claimed'
out="$(ops '{"attention":{"add":[{"id":"acme-3","why":"due"}]}}' "$T/none")"
assert_contains "attention on a claimed bead, plan missing: a proposal" "$out" $'proposal\tacme-3\tattention\tattention\tdue\tplan missing'

# --- plan state ---
D='{"sprint":{"now":[{"id":"acme-1","why":"g"}],"leaving":[{"id":"acme-4","why":"l"},{"id":"acme-5","why":"l"},{"id":"acme-8","why":"l"}]},"changes":[{"id":"acme-10","kind":"icebox","why":"i","protected":false}],"attention":{"add":[{"id":"acme-9","why":"d"}]}}'
mkdir -p "$T/stale"; printf 'date: 2026-08-01\n' > "$T/stale/goals.md"; cp "$FX/plan/protected.md" "$T/stale/"
out="$(ops "$D" "$T/stale")"
assert_eq "stale plan: every line is a proposal or dropped" "$(printf '%s\n' "$out" | grep -vc '^proposal')" "0"
assert_contains "stale plan: the reason" "$out" $'proposal\tacme-1\twave\twave:1\tNOW: g\tplan stale'
assert_eq "stale plan: sprint, changes, attention proposals in that order" \
  "$(printf '%s\n' "$out" | grep '^proposal' | cut -f2 | tr '\n' ' ')" "acme-1 acme-4 acme-5 acme-8 acme-10 acme-9 "
out="$(ops "$D" "$T/none")"
assert_contains "missing plan: proposals too" "$out" $'proposal\tacme-10\ticebox\ticebox\ti\tplan missing'
out="$("$WG" ops "$RUN" "$T/store")"
assert_contains "no --plan means a missing plan" "$out" $'plan missing'

mkdir -p "$T/noprot"; cp "$FX/plan/goals.md" "$T/noprot/"
assert_eq "plan without protected.md is missing, though goals.md is fresh" \
  "$(py "p = g.read_plan('$T/noprot'); print(g.plan_state(p, datetime.date(2026,10,23)))")" "missing"
out="$(ops "$D" "$T/noprot")"
assert_contains "... so everything is proposed" "$out" $'proposal\tacme-10\ticebox\ticebox\ti\tplan missing'
mkdir -p "$T/two"; cp "$FX/plan/goals.md" "$T/two/"; printf 'labels: a\n\nmore:\nlabels: b, c\n' > "$T/two/protected.md"
assert_eq "protected.md: every labels: line counts" \
  "$(py "print(sorted(g.read_plan('$T/two').protected_labels))")" "['a', 'b', 'c']"

# --- malformed input ---
printf '{"sprint": ' > "$RUN/decisions.json"
out="$("$WG" ops "$RUN" "$T/store" --plan "$FX/plan" 2>"$T/err")"; rc=$?
assert_eq "malformed decisions.json: exit 3" "$rc" "3"
assert_contains "... says so on stderr" "$(cat "$T/err")" "decisions.json unreadable"
assert_eq "... and prints nothing" "$out" ""
printf '[1]' > "$RUN/decisions.json"; "$WG" ops "$RUN" "$T/store" --plan "$FX/plan" >/dev/null 2>&1
assert_eq "decisions.json not an object: exit 3" "$?" "3"
rm "$RUN/decisions.json"; "$WG" ops "$RUN" "$T/store" >/dev/null 2>&1
assert_eq "missing decisions.json: exit 3" "$?" "3"

out="$(ops '{"sprint":{"now":"acme-1","next":[{"id":"acme-1","why":"n"}]},"changes":[{"id":"acme-10","kind":"icebox","why":"i","protected":false}]}')"
assert_contains "wrong-typed section is dropped" "$out" $'dropped\tsprint.now: bad field now'
assert_contains "... and the rest is kept (next)" "$out" $'acme-1\twave\twave:2\t'
assert_contains "... and the rest is kept (changes)" "$out" $'acme-10\ticebox'
assert_not_contains "... and an unreadable NOW list unwaves nothing" "$out" $'acme-4\tunwave'

# --- bd failures fail closed ---
printf '{}' > "$RUN/decisions.json"
FAKE_BD_DIR="$T/bd" ; mkdir -p "$T/bd"; echo 1 > "$T/bd/rc"; echo "boom" > "$T/bd/stderr"
out="$(FAKE_BD_DIR="$T/bd" "$WG" ops "$RUN" "$T/store" --plan "$FX/plan" 2>"$T/err")"; rc=$?
assert_eq "bd failure: exit 4" "$rc" "4"
assert_contains "bd failure: message" "$(cat "$T/err")" "bd list exited 1"
assert_eq "bd failure: no stdout" "$out" ""
echo "not json" > "$T/bd/stdout"; echo 0 > "$T/bd/rc"; rm "$T/bd/stderr"
FAKE_BD_DIR="$T/bd" "$WG" ops "$RUN" "$T/store" >/dev/null 2>&1
assert_eq "bd output that is not a bead list: exit 4" "$?" "4"

# --- apply and undo ---
# A fresh store and run dir per case; fakes write for real (FAKE_BD_STATEFUL) and log every call.
fresh() {
  chmod -R u+w "$T/r" 2>/dev/null; rm -rf "$T/s" "$T/r"; mkstore "$T/s"; mkdir -p "$T/r"
  python3 - "$FX/beads.json" "$T/s/.beads/fake.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
for x in b: x["updated_at"] = "2026-10-01T00:00:00Z"
b[3]["notes"] = "kept from before"
json.dump(b, open(sys.argv[2], "w"))
PY
  : > "$T/bd.log"; : > "$T/argv.log"
}
bead() { python3 -c "import json,sys; print(json.dumps([b for b in json.load(open('$T/s/.beads/fake.json')) if b['id']=='$1'][0], sort_keys=True))"; }
field() { bead "$1" | python3 -c "import json,sys; print(json.load(sys.stdin).get('$2', ''))"; }
# chk: checks too long for $(…) with a heredoc, which bash 3.2 misparses
cat > "$T/chk.py" <<'PY'
import json, sys
if sys.argv[1] == "applied":
    t = sys.argv[2]
    live = {b["id"]: b for b in json.load(open(t + "/s/.beads/fake.json"))}
    rec = [json.loads(l) for l in open(t + "/r/applied.jsonl")]
    print(len(rec) == 3 and all(r["updated_at"] == live[r["id"]]["updated_at"] != "2026-10-01T00:00:00Z" for r in rec))
elif sys.argv[1] == "close":
    c = [c for c in map(json.loads, open(sys.argv[2])) if "close" in c][0]
    r = [a for a in c if "$(touch" in a]
    print(len(r), r[0].startswith("--reason="), "\n" in r[0])
else:
    calls = [json.loads(l) for l in open(sys.argv[2])]
    u = [c for c in calls if "update" in c and "acme-9" in c][0]
    note = u[u.index("--append-notes") + 1]
    print(sum("$(touch" in a for a in u), "\nsecond line" in note, "second line; touch" in note)
PY
chk() { python3 "$T/chk.py" "$1" "$2"; }
export FAKE_BD_STATEFUL=1 FAKE_BD_LOG="$T/bd.log" FAKE_BD_ARGV_LOG="$T/argv.log"
apply() { "$WG" apply "$T/r" "$T/s" --plan "$FX/plan" "$@"; }
undo() { "$WG" undo "$T/r" "$@"; }
HOSTILE=$'due soon $(touch '"$T"$'/pwned) `touch '"$T"$'/pwned2`\nsecond line; touch '"$T"$'/pwned3'
python3 - "$T/D.json" "$HOSTILE" <<'PY'
import json, sys
json.dump({"sprint": {"next": [{"id": "acme-4", "why": "slip", "protected": False}],
            "leaving": [{"id": "acme-6", "why": "out"}, {"id": "acme-7", "why": "out"}]},
 "changes": [{"id": "acme-10", "kind": "icebox", "why": "no goal", "protected": False},
             {"id": "acme-9", "kind": "priority", "to": "1", "why": "p"},
             {"id": "acme-11", "kind": "icebox", "why": "unsure"},
             {"id": "acme-1", "kind": "close", "why": "done", "protected": False},
             {"id": "acme-10", "kind": "merge", "to": "acme-9", "why": "dup"}],
 "attention": {"add": [{"id": "acme-9", "why": sys.argv[2]}]}}, open(sys.argv[1], "w"))
PY
fresh; cp "$T/D.json" "$T/r/decisions.json"
FAKE_BD_REQUIRE_FILE="$T/r/before.jsonl" apply >"$T/out" 2>"$T/err"; rc=$?
assert_eq "apply: exit 0 (before.jsonl existed, non-empty, at the first write)" "$rc" "0"
assert_eq "apply: every write has --sandbox" "$(grep -E '(^| )(update|close|undefer) ' "$T/bd.log" | grep -vc '^--sandbox ')" "0"
assert_eq "apply: wave move adds wave:2, removes wave:1" "$(field acme-4 labels)" "['wave:2']"
assert_eq "apply: icebox adds the label" "$(field acme-10 labels)" "['icebox']"
assert_contains "apply: the groomed note names the date, kind and why" "$(field acme-4 notes)" "groomed 2026-10-23: wave — NEXT: slip"
assert_contains "apply: ... after the notes it already had" "$(field acme-4 notes)" "kept from before"
assert_contains "apply: an attention op also notes attention:" "$(field acme-9 notes)" "attention: due soon"
assert_eq "apply: only the op beads were written" "$(grep -E '(^| )update ' "$T/bd.log" | awk '{print $3}' | sort | tr '\n' ' ')" "acme-10 acme-4 acme-9 "
assert_eq "apply: one update call per bead" "$(grep -cE '(^| )update ' "$T/bd.log")" "3"
assert_eq "apply: before.jsonl has one line per touched bead" "$(wc -l < "$T/r/before.jsonl" | tr -d ' ')" "3"
assert_eq "apply: before.jsonl keeps the notes and updated_at from before" \
  "$(python3 -c "import json; r=[json.loads(l) for l in open('$T/r/before.jsonl')]; b=[x for x in r if x['id']=='acme-4'][0]; print(b['labels'], b['priority'], b['status'], b['notes'], b['updated_at'])")" \
  "['wave:1'] 2 open kept from before 2026-10-01T00:00:00Z"
assert_eq "apply: applied.jsonl stores each bead's updated_at read back after the writes" "$(chk applied "$T")" "True"
assert_eq "apply: proposals.json holds the proposals, in order" \
  "$(python3 -c "import json; print([(p['id'], p['kind']) for p in json.load(open('$T/r/proposals.json'))])")" \
  "[('acme-6', 'unwave'), ('acme-7', 'unwave'), ('acme-9', 'priority'), ('acme-11', 'icebox'), ('acme-1', 'close'), ('acme-10', 'merge')]"
assert_eq "hostile why: nothing executed" "$(ls "$T" | grep -c '^pwned')" "0"
assert_eq "hostile why: one argv element, newline-free, behind --append-notes" "$(chk argv "$T/argv.log")" "1 False True"
assert_eq "apply: argv starts bd --sandbox update ID" "$(python3 -c "import json; print([json.loads(l) for l in open('$T/argv.log') if 'acme-9' in l and 'update' in l][0][:3])")" "['--sandbox', 'update', 'acme-9']"
assert_contains "apply: summary line on stdout" "$(cat "$T/out")" "applied 3"
apply >/dev/null 2>"$T/err"; assert_eq "apply: a second full apply of a run is refused" "$?" "7"
assert_contains "... and says why" "$(cat "$T/err")" "already applied"

# undo
undo >"$T/out" 2>"$T/err"; rc=$?
assert_eq "undo: exit 0" "$rc" "0"
assert_eq "undo: labels restored" "$(field acme-4 labels)" "['wave:1']"
assert_eq "undo: labels restored to empty" "$(field acme-10 labels)" "[]"
assert_eq "undo: notes restored exactly, no note appended" "$(field acme-4 notes)" "kept from before"
assert_eq "undo: notes restored to none" "$(field acme-9 notes)" ""
assert_eq "undo: appends no note anywhere" "$(grep -c 'groomed undo' "$T/s/.beads/fake.json")" "0"
assert_eq "undo: writes pass --sandbox" "$(grep -E '(^| )update ' "$T/bd.log" | grep -vc '^--sandbox ')" "0"
assert_eq "undo: undone.jsonl records the three beads" "$(wc -l < "$T/r/undone.jsonl" | tr -d ' ')" "3"
out="$(undo 2>&1)"; rc=$?
assert_eq "undo: idempotent, exit 0" "$rc" "0"
assert_contains "undo: names an already-undone bead" "$out" "acme-4: already undone"
assert_eq "undo: ... and writes nothing more" "$(grep -cE '(^| )update ' "$T/bd.log")" "6"

# undo refuses what changed
fresh; printf '%s' '{"changes":[{"id":"acme-10","kind":"icebox","why":"w","protected":false}]}' > "$T/r/decisions.json"
apply >/dev/null 2>&1
python3 - "$T/s/.beads/fake.json" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p))
for x in b:
    if x["id"] == "acme-10": x["priority"], x["updated_at"] = 0, "2026-10-23T13:00:00Z"
json.dump(b, open(p, "w"))
PY
out="$(undo acme-10 2>&1)"; rc=$?
assert_eq "undo: a bead changed after the run is refused" "$rc" "8"
assert_contains "undo: ... naming it" "$out" "acme-10 changed since the run; not undone"
assert_eq "undo: ... and left alone" "$(field acme-10 labels)" "['icebox']"
fresh; printf '%s' '{"changes":[{"id":"acme-10","kind":"icebox","why":"w","protected":false}]}' > "$T/r/decisions.json"
apply >/dev/null 2>&1
python3 - "$T/s/.beads/fake.json" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p))
for x in b:
    if x["id"] == "acme-10": x["labels"].append("sneaky")   # same updated_at: the state check still sees it
json.dump(b, open(p, "w"))
PY
undo acme-10 >/dev/null 2>&1; assert_eq "undo: a changed label set is refused even when updated_at matches" "$?" "8"
undo acme-1 >"$T/out" 2>&1; rc=$?
assert_eq "undo: a bead not in the run: skipped, non-zero" "$rc" "8"
assert_contains "undo: ... says so" "$(cat "$T/out")" "acme-1: not in this run"

# proposals, then undo of priority, status and labels
fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1
ix() { python3 -c "import json; print([i+1 for i,p in enumerate(json.load(open('$T/r/proposals.json'))) if p['kind']=='$1'][0])"; }
PRI=$(ix priority); CLO=$(ix close); MER=$(ix merge); ICE=$(ix icebox)
apply --proposal "$PRI" >"$T/out" 2>&1; rc=$?
assert_eq "proposal: priority applies, exit 0" "$rc" "0"
assert_eq "proposal: the bead has the priority" "$(field acme-9 priority)" "1"
assert_eq "proposal: only that bead was written" "$(field acme-1 status)" "open"
apply --proposal "$PRI" >/dev/null 2>"$T/err"; assert_eq "proposal: the same one twice is refused" "$?" "7"
assert_contains "proposal: ... says so" "$(cat "$T/err")" "already applied"
apply --proposal "$MER" >/dev/null 2>"$T/err"; assert_eq "proposal: merge is not applied, non-zero" "$?" "7"
assert_contains "proposal: merge is by hand" "$(cat "$T/err")" "proposal $MER (merge) is applied by hand in review"
apply --proposal 99 >/dev/null 2>&1; assert_eq "proposal: no such number is refused" "$?" "7"
apply --proposal "$CLO" >/dev/null 2>&1
assert_eq "proposal: close sets the status" "$(field acme-1 status)" "closed"
assert_contains "proposal: close passes --reason" "$(grep -E '(^| )close ' "$T/bd.log")" "--reason=done"
apply --proposal "$ICE" >/dev/null 2>&1
assert_eq "proposal: icebox applies" "$(field acme-11 labels)" "['icebox']"
undo >"$T/out" 2>&1; rc=$?
assert_eq "undo after proposals: exit 0" "$rc" "0"
assert_eq "undo: priority back" "$(field acme-9 priority)" "2"
assert_eq "undo: status back" "$(field acme-1 status)" "open"
assert_eq "undo: proposal icebox back" "$(field acme-11 labels)" "[]"
assert_eq "undo: a bead touched twice goes back to its first before-state" "$(field acme-9 labels)" "[]"

# failures
fresh; cp "$T/D.json" "$T/r/decisions.json"
FAKE_BD_UPDATE_FAIL_ID=acme-9 apply >"$T/out" 2>"$T/err"; rc=$?
assert_eq "apply: a failing write stops the run, exit 5" "$rc" "5"
assert_contains "apply: ... naming the bead" "$(cat "$T/err")" "acme-9"
assert_eq "apply: ... earlier beads stay applied and recorded, and so does the failed one, with its error" \
  "$(python3 -c "import json; print([(r['id'], 'error' in r) for r in map(json.loads, open('$T/r/applied.jsonl'))])")" \
  "[('acme-4', False), ('acme-10', False), ('acme-9', True)]"
assert_eq "apply: ... before.jsonl covers every bead the run might touch" "$(wc -l < "$T/r/before.jsonl" | tr -d ' ')" "3"
n=$(grep -cE '(^| )update ' "$T/bd.log")
out="$(undo 2>&1)"; rc=$?
assert_eq "undo after a failed run: exit 0" "$rc" "0"
assert_eq "undo after a failed run: the applied beads are restored" "$(field acme-4 labels)" "['wave:1']"
assert_eq "undo: the bead whose write failed needed no write" "$(grep -cE '(^| )update ' "$T/bd.log")" "$((n + 2))"
fresh; cp "$T/D.json" "$T/r/decisions.json"
FAKE_BD_UPDATE_FAIL_ID=acme-4 apply >/dev/null 2>&1
assert_contains "undo: a bead the run never reached is skipped" "$(undo 2>&1)" "acme-10: not applied"
fresh; cp "$T/D.json" "$T/r/decisions.json"; chmod 555 "$T/r"
if [ "$(id -u)" != 0 ]; then
  apply >/dev/null 2>"$T/err"; rc=$?
  assert_eq "apply: unwritable run dir: exit 6" "$rc" "6"
  assert_eq "apply: ... nothing applied" "$(grep -cE '(^| )(update|close) ' "$T/bd.log")" "0"
fi
chmod 755 "$T/r"
fresh; printf '{}' > "$T/r/decisions.json"; apply --proposal 1 >/dev/null 2>&1
assert_eq "apply --proposal with no such proposal: refused" "$?" "7"
fresh; printf '{' > "$T/r/decisions.json"; apply >/dev/null 2>&1
assert_eq "apply: unreadable decisions: exit 3" "$?" "3"
assert_eq "... nothing applied" "$(grep -cE '(^| )update ' "$T/bd.log")" "0"

# --- fix round 1 ---
# edit ID KEY VALUE(JSON): a human editing a bead behind the run's back
edit() { python3 - "$T/s/.beads/fake.json" "$1" "$2" "$3" <<'PY'
import json, sys
p, id, k, v = sys.argv[1:]
b = json.load(open(p))
for x in b:
    if x["id"] == id:
        x[k] = json.loads(v); x["updated_at"] = "2026-10-23T13:30:00Z"
json.dump(b, open(p, "w"))
PY
}
addbead() { python3 - "$T/s/.beads/fake.json" "$1" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p)); b.append(json.loads(sys.argv[2])); json.dump(b, open(p, "w"))
PY
}
pnum() { python3 -c "import json; print([i+1 for i,p in enumerate(json.load(open('$T/r/proposals.json'))) if p['kind']=='$1'][0])"; }
nwrites() { grep -cE '(^| )(update|close|undefer) ' "$T/bd.log"; }

# I1: a write that can't be recorded is reported as written, not as "nothing applied"
fresh; cp "$T/D.json" "$T/r/decisions.json"; : > "$T/r/applied.jsonl"; chmod 444 "$T/r/applied.jsonl"
if [ "$(id -u)" != 0 ]; then
  apply >"$T/out" 2>"$T/err"; rc=$?
  assert_eq "unrecordable write: exit 5, not 6" "$rc" "5"
  assert_contains "... says the bead was written but not recorded" "$(cat "$T/err")" "acme-4"
  assert_contains "... " "$(cat "$T/err")" "written but not recorded"
  assert_not_contains "... and does not claim nothing was applied" "$(cat "$T/err")" "nothing applied"
  assert_contains "... and prints the manual restore argv" "$(cat "$T/err")" "--sandbox update acme-4"
  assert_contains "... restoring the wave label" "$(cat "$T/err")" "--add-label wave:1"
  assert_eq "... and stops after that bead" "$(grep -cE '(^| )update ' "$T/bd.log")" "1"
fi
chmod 644 "$T/r/applied.jsonl"

# I2: undo checks the chain of applies
fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1
PRI=$(pnum priority)
edit acme-9 labels '["human"]'
apply --proposal "$PRI" >/dev/null 2>&1
out="$(undo 2>&1)"; rc=$?
assert_eq "undo: a human edit between two applies is refused, exit 8" "$rc" "8"
assert_contains "... naming the bead" "$out" "acme-9 changed since the run; not undone"
assert_eq "... leaving it alone" "$(field acme-9 labels)" "['human']"
assert_eq "... while the other beads are restored" "$(field acme-4 labels)" "['wave:1']"
fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1
PRI=$(pnum priority); undo >/dev/null 2>&1
apply --proposal "$PRI" >/dev/null 2>&1
assert_eq "a proposal applied after an undo: the bead has it" "$(field acme-9 priority)" "1"
out="$(undo 2>&1)"; rc=$?
assert_eq "... and is undoable, exit 0" "$rc" "0"
assert_contains "... the bead is restored, not 'already undone'" "$out" "acme-9: restored"
assert_eq "... to its priority" "$(field acme-9 priority)" "2"
assert_contains "... earlier beads are still 'already undone'" "$out" "acme-4: already undone"

# I2 again: a before line with no applied line (a run that stopped) must not pair with a later apply
fresh; cp "$T/D.json" "$T/r/decisions.json"; FAKE_BD_UPDATE_FAIL_ID=acme-4 apply >/dev/null 2>&1
PRI=$(pnum priority)
edit acme-9 labels '["human"]'
apply --proposal "$PRI" >/dev/null 2>&1
assert_eq "stopped run, human edit, proposal: the proposal applied" "$(field acme-9 priority)" "1"
out="$(undo 2>&1)"; rc=$?
assert_eq "... undo refuses the edited bead, exit 8" "$rc" "8"
assert_contains "... naming it" "$out" "acme-9 changed since the run; not undone"
assert_eq "... and keeps the human edit" "$(field acme-9 labels)" "['human']"
assert_eq "... and the priority it was left with" "$(field acme-9 priority)" "1"
# a bead never applied in a stopped run is restorable to the state before its first real apply
fresh; cp "$T/D.json" "$T/r/decisions.json"; FAKE_BD_UPDATE_FAIL_ID=acme-4 apply >/dev/null 2>&1
apply --proposal "$(pnum priority)" >/dev/null 2>&1
assert_contains "stopped run then a proposal, no edit: undo restores it" "$(undo 2>&1)" "acme-9: restored"
assert_eq "... to its priority" "$(field acme-9 priority)" "2"

# wb-wz2: a proposal whose write failed can be applied again once the cause is fixed
fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1
PRI=$(pnum priority)
FAKE_BD_UPDATE_FAIL_ID=acme-9 apply --proposal "$PRI" >/dev/null 2>"$T/err"
assert_eq "retry: the first try fails, exit 5" "$?" "5"
apply --proposal "$PRI" >"$T/out" 2>"$T/err"; rc=$?
assert_eq "retry: a failed proposal applies on a second try, exit 0" "$rc" "0"
assert_eq "retry: ... the bead has it" "$(field acme-9 priority)" "1"
apply --proposal "$PRI" >/dev/null 2>"$T/err"; assert_eq "retry: ... and once it went through, a third is refused" "$?" "7"
assert_contains "retry: ... as already applied" "$(cat "$T/err")" "already applied"
out="$(undo acme-9 2>&1)"; rc=$?
assert_eq "retry: undo takes the bead back, exit 0" "$rc" "0"
assert_eq "retry: ... to its priority before the first try" "$(field acme-9 priority)" "2"
assert_eq "retry: ... and its labels before the run" "$(field acme-9 labels)" "[]"
# ... but not when the failed try's read-back failed: it may have been written (fail closed)
fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1; PRI=$(pnum priority)
printf '{"id":"acme-9","proposal":%s,"error":"bd show timed out","updated_at":null,"step":"x"}\n' "$PRI" >> "$T/r/applied.jsonl"
n=$(nwrites); apply --proposal "$PRI" >/dev/null 2>"$T/err"; rc=$?
assert_eq "retry: an unverified try is refused, exit 7" "$rc" "7"
assert_contains "retry: ... saying it may have been written" "$(cat "$T/err")" "may have been written"
assert_eq "retry: ... and writes nothing" "$(nwrites)" "$n"

# wb-bh8: the restore went through but undone.jsonl can't record it: say so, exit 8, no traceback
fresh; printf '%s' '{"changes":[{"id":"acme-10","kind":"icebox","why":"w","protected":false}]}' > "$T/r/decisions.json"
apply >/dev/null 2>&1; : > "$T/r/undone.jsonl"; chmod 444 "$T/r/undone.jsonl"   # readable, not appendable
if [ "$(id -u)" != 0 ]; then
  out="$(undo 2>&1)"; rc=$?
  assert_eq "undo, unrecordable: exit 8" "$rc" "8"
  assert_not_contains "... no traceback" "$out" "Traceback"
  assert_contains "... says the bead was restored but not recorded" "$out" "acme-10: restored, but not recorded in undone.jsonl"
  assert_eq "... the restore itself stands" "$(field acme-10 labels)" "[]"
  chmod 644 "$T/r/undone.jsonl"
  out="$(undo 2>&1)"; rc=$?
  assert_eq "... a second undo refuses rather than write again, exit 8" "$rc" "8"
  assert_contains "... naming the bead" "$out" "acme-10 changed since the run; not undone"
fi
chmod 644 "$T/r/undone.jsonl"

# I3 and M4: undefer and close come back exactly, and note the op
fresh; addbead '{"id":"acme-14","title":"Later","status":"deferred","priority":2,"labels":[],"defer_until":"2027-01-05T00:00:00Z","updated_at":"2026-10-01T00:00:00Z"}'
printf '%s' '{"changes":[{"id":"acme-14","kind":"undefer","why":"back","protected":false},{"id":"acme-1","kind":"close","why":"done","protected":false}]}' > "$T/r/decisions.json"
apply >/dev/null 2>&1; UND=$(pnum undefer); CLO=$(pnum close)
apply --proposal "$UND" >/dev/null 2>&1; apply --proposal "$CLO" >/dev/null 2>&1
assert_eq "undefer: opens it and drops the date" "$(field acme-14 status) $(field acme-14 defer_until)" "open "
assert_contains "undefer: gets a groomed note (M4)" "$(field acme-14 notes)" "groomed 2026-10-23: undefer — back"
assert_contains "close: gets a groomed note (M4)" "$(field acme-1 notes)" "groomed 2026-10-23: close — done"
assert_eq "close: closed with a reason" "$(field acme-1 status) $(field acme-1 close_reason)" "closed done"
out="$(undo 2>&1)"; rc=$?
assert_eq "undo of undefer and close: exit 0" "$rc" "0"
assert_eq "undo: undefer comes back deferred with the same date" "$(field acme-14 status) $(field acme-14 defer_until)" "deferred 2027-01-05T00:00:00Z"
assert_eq "undo: close comes back open, closed_at and close_reason gone" "$(field acme-1 status)|$(field acme-1 closed_at)|$(field acme-1 close_reason)|$(field acme-1 notes)" "open|||"
assert_not_contains "undo: nothing to do by hand" "$out" "by hand"

# M5: a named bead that was never applied exits 8
fresh; cp "$T/D.json" "$T/r/decisions.json"; FAKE_BD_UPDATE_FAIL_ID=acme-4 apply >/dev/null 2>&1
undo acme-10 >"$T/out" 2>&1; rc=$?
assert_eq "undo ID for a bead in before.jsonl but not applied: exit 8" "$rc" "8"
assert_contains "... and says so" "$(cat "$T/out")" "acme-10: not applied"

# M8: before.jsonl unwritable (proposals.json writable): exit 6, nothing written
if [ "$(id -u)" != 0 ]; then
  fresh; cp "$T/D.json" "$T/r/decisions.json"; : > "$T/r/before.jsonl"; chmod 444 "$T/r/before.jsonl"
  apply >/dev/null 2>"$T/err"; rc=$?
  assert_eq "unwritable before.jsonl: exit 6" "$rc" "6"
  assert_eq "... nothing applied" "$(nwrites)" "0"
  assert_contains "... proposals.json was still written" "$(ls "$T/r")" "proposals.json"
  chmod 644 "$T/r/before.jsonl"
  fresh; cp "$T/D.json" "$T/r/decisions.json"; apply >/dev/null 2>&1; PRI=$(pnum priority); n=$(nwrites)
  chmod 444 "$T/r/before.jsonl"
  apply --proposal "$PRI" >/dev/null 2>"$T/err"; rc=$?
  assert_eq "unwritable before.jsonl, --proposal: exit 6" "$rc" "6"
  assert_eq "... nothing applied" "$(nwrites)" "$n"
  assert_eq "... the bead is untouched" "$(field acme-9 priority)" "2"
  chmod 644 "$T/r/before.jsonl"
fi

# M9: a hostile close reason is one argv element
fresh
python3 - "$T/r/decisions.json" "$HOSTILE" <<'PY'
import json, sys
json.dump({"changes": [{"id": "acme-1", "kind": "close", "why": sys.argv[2], "protected": False}]}, open(sys.argv[1], "w"))
PY
apply >/dev/null 2>&1; apply --proposal "$(pnum close)" >/dev/null 2>&1
assert_eq "hostile close reason: the bead is closed" "$(field acme-1 status)" "closed"
assert_eq "hostile close reason: nothing executed" "$(ls "$T" | grep -c '^pwned')" "0"
assert_eq "hostile close reason: one --reason= element, no newline" "$(chk close "$T/argv.log")" "1 True False"

unset FAKE_BD_STATEFUL FAKE_BD_LOG FAKE_BD_ARGV_LOG

# --- challenge: what to stop, always the owner's call ---
stop() { printf '{"challenge":{"hurts":{"what":"late orders","figure":"14%%","source":"scoreboard"},"stop":[%s]}%s}' "$1" "${2:-}"; }
item() { printf '{"id":"%s","do":"%s","to":"%s","why":"serves no live goal","source":"evidence.md"}' "$1" "$2" "${3:-}"; }
out="$(ops "$(stop "$(item acme-4 icebox),$(item acme-5 priority 3),$(item acme-6 close)")")"; rc=$?
assert_eq "challenge: ops exits 0" "$rc" "0"
assert_contains "challenge: icebox is a proposal" "$out" $'proposal\tacme-4\ticebox\t\tserves no live goal\tchallenge'
assert_contains "challenge: priority is a proposal, with its value" "$out" $'proposal\tacme-5\tpriority\t3\tserves no live goal\tchallenge'
assert_contains "challenge: close is a proposal" "$out" $'proposal\tacme-6\tclose\t\tserves no live goal\tchallenge'
assert_eq "challenge: nothing is applied by itself" "$(printf '%s\n' "$out" | grep -v '^proposal')" ""
out="$(ops "$(stop "$(item acme-4 icebox)" ',"changes":[{"id":"acme-4","kind":"icebox","why":"idea","protected":false},{"id":"acme-10","kind":"icebox","why":"idea","protected":false}]')")"
assert_contains "challenge: a stop bead is not iceboxed unattended" "$out" $'proposal\tacme-4\ticebox\t\tidea\tchallenged'
assert_eq "challenge: ... and is proposed once" "$(printf '%s\n' "$out" | grep -c acme-4)" "1"
assert_contains "challenge: ... another bead still is" "$out" $'acme-10\ticebox\ticebox\tidea'
out="$(ops "$(stop "$(item acme-3 icebox),$(item acme-4 recheck)")")"
assert_eq "challenge: a claimed bead or a recheck is talked through, not proposed or dropped" "$out" ""
nosrc='{"id":"acme-6","do":"close","why":"w"}'
out="$(ops "$(stop "$(item acme-99 icebox),$(item acme-10 icebox),$(item acme-4 burn)")")
$(ops "$(stop "$(item acme-5 priority 9),$nosrc,7")")"
assert_contains "challenge: unknown bead dropped" "$out" $'dropped\tchallenge: acme-99: unknown id'
assert_contains "challenge: a bead nobody is working towards is dropped" "$out" $'dropped\tchallenge: acme-10: not in the sprint, claimed or P0/P1'
assert_contains "challenge: unknown action dropped" "$out" $'dropped\tchallenge: acme-4: bad field do'
assert_contains "challenge: impossible priority dropped" "$out" $'dropped\tchallenge: acme-5: bad field to'
assert_contains "challenge: no source, no challenge" "$out" $'dropped\tchallenge: acme-6: no source'
assert_contains "challenge: a non-object is dropped" "$out" $'dropped\tchallenge: stop: bad entry'
six="$(item acme-4 icebox),$(item acme-5 icebox),$(item acme-6 icebox),$(item acme-7 icebox),$(item acme-8 icebox),$(item acme-4 close)"
assert_contains "challenge: at most five" "$(ops "$(stop "$six")")" $'dropped\tchallenge: acme-4: over 5'
out="$(ops '{"challenge":"no","sprint":{"now":[{"id":"acme-1","why":"g1"}]}}')"
assert_contains "challenge: the wrong shape is said" "$out" $'dropped\tchallenge: bad field challenge'
assert_contains "challenge: ... and the sprint still applies" "$out" $'acme-1\twave\twave:1'
out="$(ops '{"challenge":{"hurts":{"what":"x","figure":"unknown (db down)","source":"scoreboard"},"goals":[{"goal":"g","verdict":"meh","evidence":"e"}],"stop":{}}}')"
assert_contains "challenge: unknown is not evidence" "$out" $'dropped\tchallenge: hurts: "unknown" is not a figure'
assert_contains "challenge: an unknown verdict is said" "$out" $'dropped\tchallenge: goals: bad verdict'
assert_contains "challenge: a stop that is not a list is said" "$out" $'dropped\tchallenge: bad field stop'
assert_contains "challenge: what hurts needs a source" "$(ops '{"challenge":{"hurts":{"what":"x"}}}')" $'dropped\tchallenge: hurts: no source'
mkdir -p "$T/stale"; cp -R "$FX/plan/." "$T/stale"; printf 'date: 2026-01-01\n' > "$T/stale/goals.md"
assert_contains "challenge: with a stale plan it is a proposal as ever" "$(ops "$(stop "$(item acme-4 icebox)")" "$T/stale")" $'proposal\tacme-4\ticebox\t\tserves no live goal\tchallenge'

# --- run: the judge, then apply ---
# Three spaces: acme and beta have plans, gamma has none. The fake judge copies decisions.json and
# summary.md from $T/judge into the run dir; wb-groom applies them with the stateful fake bd.
TR="$(cd "$T" && pwd -P)"   # the judge is given resolved paths (macOS: /var is /private/var)
G="$TR/groom"; P="$TR/plans"; rm -rf "$G" "$P"; mkdir -p "$P" "$T/cfg-acme"
cp -R "$FX/plan" "$P/acme"; cp -R "$FX/plan" "$P/beta"; printf 'date: 2026-10-10\nAcme only.\n' > "$P/acme/calendar.md"
setup_repo "$T/ra" >/dev/null 2>&1
git -C "$T/ra" push -q origin HEAD:refs/dolt/data 2>/dev/null   # a store that syncs to a shared remote
for d in ra rb rc; do mkstore "$T/$d"; done
reset_stores() { for d in ra rb rc; do cp "$FX/beads.json" "$T/$d/.beads/fake.json"; rm -f "$T/$d/.beads/fake-clock"; done; }
cat > "$T/spaces.toml" <<EOF
[[space]]
name = "acme"
root = "$T/ra"
claude_config = "$T/cfg-acme"
protocol = "docs/PROTOCOL.md"
[[space]]
name = "beta"
root = "$T/rb"
judge_env = { HTTPS_PROXY = "http://proxy.acme.test:3128", AWS_PROFILE = "sentinel-acme-profile" }
[[space]]
name = "gamma"
root = "$T/rc"
EOF
mkdir -p "$T/judge"
printf '%s' '{"goals":[{"text":"Invoices match the books.","inferred":false}],"changes":[{"id":"acme-10","kind":"icebox","why":"no goal","protected":false},{"id":"acme-9","kind":"priority","to":"1","why":"due soon"}],"attention":{"add":[{"id":"acme-9","why":"due Nov 2"}]}}' > "$T/judge/decisions.json"
printf '# Grooming\nThe judge wrote this.\n' > "$T/judge/summary.md"
# files a hostile bead could talk the judge into writing: wb-groom must not take them
printf 'x\n' > "$T/judge/reviewed"; printf '{"id":"acme-10"}\n' > "$T/judge/before.jsonl"
export WORKBENCH_CONFIG="$T/spaces.toml" WB_GROOM_DIR="$G" WB_PLANS_DIR="$P" FAKE_CLAUDE_GROOM="$T/judge" FAKE_CLAUDE_LOG="$T/claude.log"
export FAKE_BD_STATEFUL=1 FAKE_BD_LOG="$T/bd.log"
groom() { "$WG" run "$@"; }
newest() { ls -d "$G/$1"/2* 2>/dev/null | tail -1; }
writes() { grep -cE '(^| )(update|close|undefer) ' "$T/bd.log"; }
sfield() { python3 -c "import json; print([b for b in json.load(open('$T/$1/.beads/fake.json')) if b['id']=='$2'][0].get('$3', ''))"; }
# jl EXPR: EXPR over the last fake-claude call (a = argv, c = the whole record)
jl() { python3 -c "import json; c = json.loads(open('$T/claude.log').read().splitlines()[-1]); a = c['argv']; print($1)"; }

reset_stores; : > "$T/bd.log"; : > "$T/claude.log"
CLAUDE_CONFIG_DIR="$T/elsewhere" GITHUB_TOKEN=secret AWS_SECRET_ACCESS_KEY=secret groom acme >"$T/out" 2>"$T/err"; rc=$?
R="$(newest acme)"
assert_eq "run: exit 0" "$rc" "0"
assert_eq "run: the run dir is <space>/YYYYMMDD-HHMM" "$(basename "$R" | grep -cE '^[0-9]{8}-[0-9]{4}$')" "1"
assert_contains "run: the judge's decisions are applied (bd log)" "$(cat "$T/bd.log")" "--sandbox update acme-10 --add-label icebox"
assert_eq "run: ... and in the store" "$(sfield ra acme-10 labels)" "['icebox']"
assert_eq "run: a priority change is only proposed" "$(sfield ra acme-9 priority)" "2"
assert_eq "run: attention is applied" "$(sfield ra acme-9 labels)" "['attention']"
assert_eq "run: proposals.json is in the run dir (no sprint named, so no wave moves)" "$(python3 -c "import json; print([p['kind'] for p in json.load(open('$R/proposals.json'))])")" "['priority']"
assert_eq "run: inputs.json hashes the plan files" \
  "$(python3 -c "import json, hashlib; i = json.load(open('$R/inputs.json')); f = i['plan_files']; print(f['goals.md'] == hashlib.sha256(open('$P/acme/goals.md','rb').read()).hexdigest(), f['calendar.md'] is not None, f['sources.md'], i['plan_state'])")" \
  "True True None ok"
assert_contains "run: a judge that gave no challenge is said in the summary" "$(cat "$R/summary.md")" "challenge: the judge gave none"
assert_contains "run: inputs.json covers evidence.md" "$(cat "$R/inputs.json")" '"evidence.md"'
assert_eq "judge: runs in the space root" "$(jl "c['cwd']")" "$(cd "$T/ra" && pwd -P)"
assert_eq "judge: with the space's claude_config" "$(jl "c['config']")" "$T/cfg-acme"
assert_eq "judge: print mode, settings sources off" "$(jl "a[0], a[a.index('--setting-sources') + 1] == ''")" "-p True"
assert_eq "judge: dontAsk, strict MCP, only Bash, Read and Write" \
  "$(jl "a[a.index('--permission-mode') + 1], '--strict-mcp-config' in a, a[a.index('--tools') + 1]")" "dontAsk True Bash,Read,Write"
assert_not_contains "judge: never skips permissions" "$(cat "$T/claude.log")" "dangerously"
assert_not_contains "judge: never bypassPermissions" "$(cat "$T/claude.log")" "bypassPermissions"
assert_eq "judge: the rules admit the run's bd script and scoped Read/Edit, nothing else" \
  "$(jl "sorted(json.loads(a[a.index('--settings') + 1])['permissions']['allow']) == sorted(['Bash($R/bd-readonly:*)', 'Read(/$(cd "$T/ra" && pwd -P)/**)', 'Read(/$P/acme/**)', 'Read(/$R/judge/**)', 'Edit(/$R/judge/**)'])")" "True"
assert_eq "judge: --allowedTools is the same list" \
  "$(jl "a[a.index('--allowedTools') + 1:a.index('--add-dir')] == json.loads(a[a.index('--settings') + 1])['permissions']['allow']")" "True"
assert_eq "judge: no rule names bd itself" "$(jl "[x for x in a if x.startswith('Bash(bd')]")" "[]"
assert_eq "judge: the bd script is not writable" "$(ls -l "$R/bd-readonly" | cut -c1-10)" "-r-xr-xr-x"
assert_eq "judge: its environment is the allowlist only (PWD, SHLVL, _ are the fake shell's own)" "$(jl "[k for k in c['env'] if k not in ('PATH','HOME','USER','LOGNAME','SHELL','LANG','TMPDIR','CLAUDE_CONFIG_DIR','PWD','SHLVL','_') and not k.startswith(('LC_','FAKE_CLAUDE_','__CF'))]")" "[]"
assert_eq "judge: writes only to its own dir in the run dir" "$(jl "[x for x in a if x.startswith('Edit(')] == ['Edit(/' + '$R' + '/judge/**)']")" "True"
assert_eq "judge: reads no run record" "$(jl "[x for x in a if x.startswith('Read(/$R')] == ['Read(/$R/judge/**)']")" "True"
assert_eq "judge: no unscoped Read or Write" "$(jl "'Read' in a or 'Write' in a")" "False"
assert_eq "judge: settings deny the network commands" \
  "$(jl "(lambda d: all('Bash(%s:*)' % c in d for c in ('gh','ssh','curl','wget','nc','printenv','env')))(json.loads(a[a.index('--settings') + 1])['permissions']['deny'])")" "True"
assert_eq "judge: settings deny git and the web, and not Edit (that would block Write too)" \
  "$(jl "(lambda d: ('Bash(git:*)' in d, 'WebFetch' in d, 'Edit' in d))(json.loads(a[a.index('--settings') + 1])['permissions']['deny'])")" "(True, True, False)"
assert_eq "judge: add-dir is its own dir, then the plan dir" "$(jl "a[a.index('--add-dir') + 1:a.index('--add-dir') + 3] == ['$R/judge', '$P/acme']")" "True"
assert_eq "judge: the prompt is one argv element, after --" "$(jl "a[-2] == '--' and '$R/judge/decisions.json' in a[-1] and 'acme' in a[-1]")" "True"
assert_eq "run: decisions.json and summary.md are taken from the judge's dir" "$(ls "$R/decisions.json" "$R/summary.md" | wc -l | tr -d ' ')" "2"
assert_eq "run: nothing else the judge wrote reaches the run dir" "$(ls "$R/reviewed" "$R/judge/../reviewed" 2>/dev/null; python3 -c "import json; print([r['step'] is not None for r in map(json.loads, open('$R/before.jsonl'))])")" "[True, True]"
assert_eq "judge: no placeholder left in the prompt" "$(jl "__import__('re').findall(r'\{[a-z_]+\}', a[-1])")" "[]"
assert_contains "summary: keeps the judge's text" "$(cat "$R/summary.md")" "The judge wrote this."
assert_contains "summary: says what workbench applied" "$(cat "$R/summary.md")" "applied 2 bead(s)"
assert_contains "summary: a store on a shared remote says so" "$(cat "$R/summary.md")" "This store syncs to a shared remote: changes go out with your next sync"
assert_not_contains "summary: a fresh plan does not ask for strategy" "$(cat "$R/summary.md")" "strategy session needed"
assert_not_contains "summary: no earlier runs, no count" "$(cat "$R/summary.md")" "earlier run"

# sources.md `run:` lines: wb-groom runs them before the judge, bd read-only, and hands over the output
assert_eq "sources: run: lines, list item or not, backticks (and a note after) or not; other lines ignored" \
  "$(mkdir -p "$T/sp"; printf -- '- docs/X.md in the repo\n- run: `scripts/a.sh gated` (a note)\nrun: scripts/b.sh\n  * run: `c d`\nnot run: x\n' > "$T/sp/sources.md"; py "print(g.source_commands('$T/sp'))")" \
  "['scripts/a.sh gated', 'scripts/b.sh', 'c d']"
assert_eq "sources: no plan dir, no commands" "$(py "print(g.source_commands(None))")" "[]"
mkdir -p "$T/st/scripts"; printf '#!/bin/sh\nsleep 30 &\necho $! > "$1/child"\nsleep 30\n' > "$T/st/scripts/hang.sh"; chmod +x "$T/st/scripts/hang.sh"
assert_eq "sources: a timeout reports and kills what the script started" \
  "$(py "import os; os.makedirs('$T/st/run/judge', exist_ok=True); r = g.render_sources(['scripts/hang.sh $T/st'], '$T/st', 'bd', '$T/st/run', '$T/st/run/judge', timeout=1); print(r[0]['why'])"; c="$(cat "$T/st/child")"; for _ in 1 2 3 4 5 6 7 8 9 10; do ps -p "$c" -o stat= 2>/dev/null | grep -qv Z || break; sleep 0.2; done; ps -p "$c" -o stat= 2>/dev/null | grep -qv Z && echo alive || echo gone)" "timed out after 1s
gone"
printf '#!/bin/sh\npython3 -c "import os, time; os.setsid(); time.sleep(60)" &\nsleep 30\n' > "$T/st/scripts/daemon.sh"; chmod +x "$T/st/scripts/daemon.sh"
assert_eq "sources: a timeout doesn't wait on a child in its own session holding the output" \
  "$(SECONDS=0; py "r = g.render_sources(['scripts/daemon.sh'], '$T/st', 'bd', '$T/st/run', '$T/st/run/judge', timeout=1); print(r[0]['why'])"; [ "$SECONDS" -lt 20 ] && echo quick || echo slow)" "timed out after 1s
quick"
mkdir -p "$T/rb/scripts"
printf '#!/bin/sh\nprintf "\\033[1mOVERVIEW\\033[0m %%s\\n" "$1"\nbd list -n 0 --json >/dev/null && echo "bd ok"\n' > "$T/rb/scripts/ov.sh"
printf '#!/bin/sh\necho broken >&2\nexit 3\n' > "$T/rb/scripts/bad.sh"
printf '#!/bin/sh\n' > "$T/rb/scripts/empty.sh"
chmod +x "$T/rb/scripts/"*.sh; printf '#!/bin/sh\necho outside\n' > "$T/outside.sh"; chmod +x "$T/outside.sh"
printf -- '- run: `scripts/ov.sh money`\n- run: scripts/bad.sh\n- run: scripts/empty.sh\n- run: ../outside.sh\n' > "$P/beta/sources.md"
reset_stores; : > "$T/claude.log"; : > "$T/bd.log"
groom beta >/dev/null 2>&1
RS="$(newest beta)"
assert_eq "sources: the output is in the judge's dir, colours stripped" "$(sed 1d "$RS/judge/sources/1-ov.sh.txt")" "OVERVIEW money
bd ok"
assert_contains "sources: ... headed by the command" "$(head -1 "$RS/judge/sources/1-ov.sh.txt")" "# scripts/ov.sh money"
assert_contains "sources: the script's bd is bd --readonly --sandbox" "$(cat "$RS/source-bin/bd")" "--readonly --sandbox \"\$@\""
assert_eq "sources: ... and the judge can't write it" "$(ls -l "$RS/source-bin/bd" | cut -c1-10)" "-r-xr-xr-x"
assert_eq "sources: only the one that read is written" "$(ls "$RS/judge/sources")" "1-ov.sh.txt"
assert_contains "sources: the prompt points the judge at the output" "$(jl "a[-1]")" "\`scripts/ov.sh money\` -> $RS/judge/sources/1-ov.sh.txt"
assert_contains "sources: a failing one is in the prompt with why" "$(jl "a[-1]")" "\`scripts/bad.sh\` could not be read: exited 3: broken"
assert_contains "sources: ... and in summary.md" "$(cat "$RS/summary.md")" "Source \`scripts/bad.sh\` (sources.md) could not be read: exited 3: broken"
assert_contains "sources: one that prints nothing is reported" "$(cat "$RS/summary.md")" "\`scripts/empty.sh\` (sources.md) could not be read: printed nothing"
assert_contains "sources: one outside the space root is not run" "$(cat "$RS/summary.md")" "\`../outside.sh\` (sources.md) could not be read: not run: must name a script inside the space root"
assert_eq "sources: recorded in inputs.json" "$(python3 -c "import json; print([r['ok'] for r in json.load(open('$RS/inputs.json'))['sources']])")" "[True, False, False, False]"
assert_eq "sources: the judge's rules are unchanged (bd-readonly, scoped Read/Edit)" \
  "$(jl "sorted(json.loads(a[a.index('--settings') + 1])['permissions']['allow']) == sorted(['Bash($RS/bd-readonly:*)', 'Read(/$(cd "$T/rb" && pwd -P)/**)', 'Read(/$P/beta/**)', 'Read(/$RS/judge/**)', 'Edit(/$RS/judge/**)'])")" "True"
assert_eq "sources: no placeholder left in the prompt" "$(jl "__import__('re').findall(r'\{[a-z_]+\}', a[-1])")" "[]"
rm -f "$P/beta/sources.md"; rm -rf "$T/rb/scripts"
assert_contains "sources: none named says so in the prompt" "$(: > "$T/claude.log"; groom beta >/dev/null 2>&1; jl "a[-1]")" "none (sources.md has no run: lines)"

# beta: no claude_config, so the judge gets none, even with one in the environment
: > "$T/claude.log"
CLAUDE_CONFIG_DIR="$T/elsewhere" groom beta >/dev/null 2>&1
assert_eq "judge: no claude_config, CLAUDE_CONFIG_DIR unset" "$(jl "c['config']")" "None"
# beta's judge_env: added to the judge's environment, over the caller's; the rest still stays out
: > "$T/claude.log"
HTTPS_PROXY=http://caller.test GITHUB_TOKEN=secret FAKE_CLAUDE_LOG_VALUES=HTTPS_PROXY,AWS_PROFILE,GITHUB_TOKEN groom beta >/dev/null 2>&1
RB="$(newest beta)"
assert_eq "judge_env: the space's variables reach the judge, its value over the caller's" \
  "$(jl "c['values']")" "{'HTTPS_PROXY': 'http://proxy.acme.test:3128', 'AWS_PROFILE': 'sentinel-acme-profile', 'GITHUB_TOKEN': None}"
assert_eq "judge_env: inputs.json names the variables" "$(python3 -c "import json; print(json.load(open('$RB/inputs.json'))['judge_env'])")" "['AWS_PROFILE', 'HTTPS_PROXY']"
assert_eq "judge_env: no value is written to the run dir" "$(grep -rl 'sentinel-acme-profile\|proxy.acme.test' "$RB" | wc -l | tr -d ' ')" "0"
assert_eq "judge_env: the bd script doesn't get them" "$(grep -c 'HTTPS_PROXY\|AWS_PROFILE' "$RB/bd-readonly")" "0"
assert_not_contains "summary: no remote, no remote line" "$(cat "$(newest beta)/summary.md")" "shared remote"

# a second run in the same minute gets its own dir, and counts the first as unreviewed
groom acme >/dev/null 2>&1
R2="$(newest acme)"
assert_eq "run: a second run in the same minute has its own dir" "$(ls -d "$G/acme"/2* | wc -l | tr -d ' ')" "2"
assert_contains "summary: earlier runs not yet reviewed" "$(cat "$R2/summary.md")" "1 earlier runs not yet reviewed"
touch "$R/reviewed"; groom acme >/dev/null 2>&1
assert_contains "summary: a reviewed run is not counted" "$(cat "$(newest acme)/summary.md")" "1 earlier runs not yet reviewed"
FAKE_CLAUDE_RC=3 groom acme >/dev/null 2>&1; groom acme >/dev/null 2>&1
assert_contains "summary: a failed run (nothing to review) is not counted" "$(cat "$(newest acme)/summary.md")" "2 earlier runs not yet reviewed"

# missing plan: the judge runs, nothing is written, and the summary leads with strategy
reset_stores; : > "$T/bd.log"
groom gamma >/dev/null 2>"$T/err"; rc=$?
R="$(newest gamma)"
assert_eq "missing plan: exit 0" "$rc" "0"
assert_eq "missing plan: no bd writes" "$(writes)" "0"
assert_eq "missing plan: summary leads 'strategy session needed'" "$(head -1 "$R/summary.md" | cut -c1-25)" "strategy session needed ("
assert_eq "missing plan: the ops are left as proposals" "$(python3 -c "import json; print(len(json.load(open('$R/proposals.json'))) > 0)")" "True"
assert_eq "missing plan: inputs.json says so" "$(python3 -c "import json; print(json.load(open('$R/inputs.json'))['plan_state'])")" "missing"
# a stale plan: the same, and the summary says which
cp "$P/acme/goals.md" "$T/goals.keep"; printf 'date: 2026-08-01\n' > "$P/acme/goals.md"; : > "$T/bd.log"
groom acme >/dev/null 2>&1; rc=$?
assert_eq "stale plan: exit 0, no bd writes" "$rc $(writes)" "0 0"
assert_eq "stale plan: summary leads with it" "$(head -1 "$(newest acme)/summary.md" | cut -c1-36)" "strategy session needed (plan stale)"
cp "$T/goals.keep" "$P/acme/goals.md"

# the judge times out: nothing applied, even though it wrote decisions.json first
reset_stores; : > "$T/bd.log"; s=$SECONDS
# ctrl-c: the judge stops too, and the run leaves nothing to review and no failure notice
STOP="$(FAKE_CLAUDE_SLEEP=60 python3 - "$WG" "$G" <<'PY'
import glob, os, signal, subprocess, sys, time
wg, g = sys.argv[1:]
env = {**os.environ, "WB_GROOM_DIR": g}
seen = set(glob.glob(g + "/acme/2*"))
p = subprocess.Popen([wg, "run", "acme"], env=env, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                     text=True, preexec_fn=lambda: signal.signal(signal.SIGINT, signal.default_int_handler))
kids = lambda: subprocess.run(["pgrep", "-P", str(p.pid)], capture_output=True, text=True).stdout.split()
run = []
for _ in range(300):
    run = [r for r in glob.glob(g + "/acme/2*") if r not in seen and os.path.exists(r + "/judge.json")]
    if run and kids():
        break
    time.sleep(0.1)
time.sleep(0.5)
judge = kids()
os.kill(p.pid, signal.SIGINT)
err = p.communicate(timeout=20)[1]
alive = [k for k in judge if subprocess.run(["kill", "-0", k], capture_output=True).returncode == 0]
print(p.returncode, len(judge), len(alive), os.path.exists(run[0] + "/reviewed"), "stopped; nothing applied" in err)
PY
)"
assert_eq "ctrl-c: exit 130, its judge stopped, marked reviewed, says so" "$STOP" "130 1 0 True True"
rm -rf "$(newest acme)"

WB_GROOM_TIMEOUT=1 FAKE_CLAUDE_SLEEP=30 groom acme >/dev/null 2>"$T/err"; rc=$?
R="$(newest acme)"
assert_eq "timeout: exit 10" "$rc" "10"
assert_eq "timeout: no bd writes" "$(writes)" "0"
assert_eq "timeout: the judge is stopped, not waited for" "$(( SECONDS - s < 20 ))" "1"
assert_contains "timeout: summary says why" "$(cat "$R/summary.md")" "timed out after 1 s; nothing applied"
assert_eq "timeout: no before.jsonl" "$(ls "$R/before.jsonl" 2>/dev/null)" ""
# the judge fails
FAKE_CLAUDE_RC=3 groom acme >/dev/null 2>"$T/err"; rc=$?
assert_eq "judge failed: exit 10" "$rc" "10"
assert_contains "judge failed: summary says why" "$(cat "$(newest acme)/summary.md")" "the judge failed (exit 3); nothing applied"
assert_contains "judge failed: summary names the files with the detail" "$(cat "$(newest acme)/summary.md")" "see judge.json and judge.err in the run dir"
assert_eq "judge failed: no bd writes" "$(writes)" "0"
assert_not_contains "judge failed: no login words without a login error" "$(cat "$(newest acme)/summary.md")" "log in"
# the judge's login expired: the summary says so and what fixes it
FAKE_CLAUDE_RC=1 FAKE_CLAUDE_OUT='{"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate: OAuth session expired and could not be refreshed"}' \
  groom acme >/dev/null 2>"$T/err"; rc=$?
assert_eq "login expired: exit 10" "$rc" "10"
assert_contains "login expired: summary quotes the judge's error" "$(cat "$(newest acme)/summary.md")" "the judge failed (exit 1): Failed to authenticate: OAuth session expired"
assert_contains "login expired: summary says the fix" "$(cat "$(newest acme)/summary.md")" "log in again on the space's Claude account"
# wb-5gf: a run that stops with nothing applied posts a macOS notification; a run that applied doesn't
osa() { python3 -c "import json; r=[json.loads(l) for l in open('$T/osa.log')]; print(len(r)); [print(x[-2], '|', x[-1]) for x in r]" 2>/dev/null || echo 0; }
rm -f "$T/osa.log"; FAKE_OSA_ARGV_LOG="$T/osa.log" FAKE_CLAUDE_RC=3 groom acme >/dev/null 2>&1
assert_eq "notify: a failed judge posts one notification" "$(osa | head -1)" "1"
assert_contains "notify: ... titled with the space" "$(osa)" "| workbench: grooming failed in acme"
assert_contains "notify: ... saying why" "$(osa)" "the judge failed (exit 3); nothing applied"
rm -f "$T/osa.log"; FAKE_OSA_ARGV_LOG="$T/osa.log" FAKE_CLAUDE_RC=1 FAKE_CLAUDE_OUT='{"type":"result","is_error":true,"result":"Failed to authenticate: OAuth session expired"}' \
  groom acme >/dev/null 2>&1
assert_contains "notify: an expired login says what fixes it" "$(osa)" "Claude login expired: log in again on the space's Claude account"
rm -f "$T/osa.log"; FAKE_OSA_RC=1 FAKE_OSA_ERR=boom FAKE_CLAUDE_RC=3 groom acme >/dev/null 2>"$T/err"; rc=$?
assert_eq "notify: a failing osascript doesn't change the exit" "$rc" "10"
assert_not_contains "notify: ... nor shows its error" "$(cat "$T/err")" "boom"
assert_contains "notify: ... and the summary is still written" "$(cat "$(newest acme)/summary.md")" "the judge failed (exit 3)"
reset_stores; rm -f "$T/osa.log"; FAKE_OSA_ARGV_LOG="$T/osa.log" groom acme >/dev/null 2>&1
assert_eq "notify: a run that applied posts nothing" "$(osa)" "0"
reset_stores; rm -f "$T/osa.log"; FAKE_OSA_ARGV_LOG="$T/osa.log" FAKE_BD_UPDATE_FAIL_ID=acme-10 groom acme >/dev/null 2>&1
assert_contains "notify: an apply that stopped partway posts too" "$(osa)" "apply stopped (exit 5); see apply.log"
reset_stores; : > "$T/bd.log"
# the judge leaves no decisions.json
mkdir -p "$T/judge2"; printf 'I could not finish.\n' > "$T/judge2/summary.md"
FAKE_CLAUDE_GROOM="$T/judge2" groom acme >/dev/null 2>"$T/err"; rc=$?
assert_eq "no decisions.json: exit 10" "$rc" "10"
assert_contains "no decisions.json: summary names the judge's output" "$(cat "$(newest acme)/summary.md")" "see judge.json and judge.err in the run dir"
assert_contains "no decisions.json: summary says why" "$(cat "$(newest acme)/summary.md")" "the judge left no decisions.json; nothing applied"
assert_contains "no decisions.json: ... and keeps the judge's words" "$(cat "$(newest acme)/summary.md")" "I could not finish."
assert_eq "no decisions.json: no bd writes" "$(writes)" "0"

# a held lock: a second run refuses and starts nothing
n=$(ls -d "$G/acme"/2* 2>/dev/null | wc -l); mkdir -p "$G/acme"; rm -f "$T/locked"
python3 -c "import fcntl, os, sys, time; f = open('$G/acme/.lock', 'a'); fcntl.flock(f, fcntl.LOCK_EX); open('$T/locked', 'w').close(); time.sleep(10)" &
lp=$!
i=0; while [ ! -f "$T/locked" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
: > "$T/claude.log"
groom acme >/dev/null 2>"$T/err"; rc=$?
kill $lp 2>/dev/null; wait $lp 2>/dev/null
assert_eq "lock: a second run exits 9" "$rc" "9"
assert_contains "lock: and says why" "$(cat "$T/err")" "a grooming run is in progress"
assert_eq "lock: no judge, no new run dir" "$(wc -c < "$T/claude.log" | tr -d ' ') $(ls -d "$G/acme"/2* | wc -l)" "0 $n"
groom acme >/dev/null 2>&1; assert_eq "lock: released when its holder ends" "$?" "0"

# --all: spaces with a plan; one broken store does not stop the others
reset_stores; : > "$T/bd.log"; rm -rf "$G"; rm "$T/rb/.beads/fake.json"
groom --all >"$T/out" 2>"$T/err"; rc=$?
assert_eq "--all: exit 1 when a space failed" "$rc" "1"
assert_eq "--all: the good space is applied" "$(sfield ra acme-10 labels)" "['icebox']"
assert_contains "--all: names the failed space" "$(cat "$T/err")" "failed: beta (exit 4)"
assert_eq "--all: a space with no plan dir is not run" "$(ls "$G" | tr '\n' ' ')" "acme beta "
assert_contains "--all: the broken space's summary says why" "$(cat "$(newest beta)/summary.md")" "bd could not be read"
cp "$FX/beads.json" "$T/rb/.beads/fake.json"
groom --all >/dev/null 2>&1; assert_eq "--all: exit 0 when all ran" "$?" "0"

groom nope >/dev/null 2>"$T/err"; assert_eq "run: an unknown space exits 2" "$?" "2"
assert_contains "... and says so" "$(cat "$T/err")" "no space named nope"
groom >/dev/null 2>&1; assert_eq "run: no space is usage" "$?" "2"
WB_GROOM_TIMEOUT=soon groom acme >/dev/null 2>"$T/err"; assert_eq "run: a bad WB_GROOM_TIMEOUT exits 2" "$?" "2"
assert_contains "... and says so" "$(cat "$T/err")" "WB_GROOM_TIMEOUT is not a number"

# attention applied to claimed beads: the label and note change, the claim does not
fresh
addbead '{"id":"acme-15","title":"Claimed, flagged","status":"in_progress","priority":1,"labels":["attention"],"notes":"attention: old reason","updated_at":"2026-10-01T00:00:00Z"}'
addbead '{"id":"acme-16","title":"Done","status":"closed","priority":2,"labels":[],"updated_at":"2026-10-01T00:00:00Z"}'
printf '%s' '{"attention":{"add":[{"id":"acme-3","why":"stale claim · due Nov 2"},{"id":"acme-16","why":"x"}],"remove":[{"id":"acme-15","why":"paid"}]}}' > "$T/r/decisions.json"
apply >"$T/out" 2>"$T/err"; rc=$?
assert_eq "claimed attention: apply exits 0" "$rc" "0"
assert_eq "claimed attention: flagged, still claimed" "$(field acme-3 labels) $(field acme-3 status)" "['wave:1', 'attention'] in_progress"
assert_contains "claimed attention: the reason is in the notes" "$(field acme-3 notes)" "attention: stale claim · due Nov 2"
assert_eq "claimed attention: unflagged, still claimed" "$(field acme-15 labels) $(field acme-15 status)" "[] in_progress"
assert_eq "claimed attention: a closed bead is never flagged" "$(field acme-16 labels)" "[]"

# a claim grooming flags, then unflags, keeps its real idle age: grooming's writes bump
# updated_at, but wb-backlog's idle days and the judge's CLAIMS (its release list) walk them back
reset_stores; rm -rf "$G"; mkdir -p "$T/judge-claim"
python3 - "$T/ra/.beads/fake.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
for b in d:
    if b["id"] == "acme-3": b["updated_at"] = "2026-09-23T10:00:00Z"  # 30 days before WB_TODAY
json.dump(d, open(sys.argv[1], "w"))
EOF
idle3() { env -u FAKE_BD_DIR "$REPO/bin/wb-backlog" list "$T/ra" | awk -F'\t' '$1 == "acme-3" {print $10}'; }
want="$(python3 -c "import datetime; print((datetime.datetime.now(datetime.timezone.utc) - datetime.datetime(2026, 9, 23, 10, tzinfo=datetime.timezone.utc)).days)")"
printf '# g\n' > "$T/judge-claim/summary.md"
printf '%s' '{"attention":{"add":[{"id":"acme-3","why":"stale claim · due Nov 2"}]}}' > "$T/judge-claim/decisions.json"
: > "$T/claude.log"; FAKE_CLAUDE_GROOM="$T/judge-claim" groom acme >/dev/null 2>&1
assert_contains "claim age: the first run's judge is told the claim's idle days" "$(jl "a[-1]")" "CLAIMS: acme-3 30d"
assert_eq "claim age: grooming flagged it, and that bumped updated_at" \
  "$(sfield ra acme-3 labels) $(sfield ra acme-3 updated_at | cut -c1-10)" "['wave:1', 'attention'] 2026-10-23"
assert_eq "claim age: wb-backlog still shows its idle days" "$(idle3)" "$want"
printf '%s' '{"attention":{"remove":[{"id":"acme-3","why":"paid"}]}}' > "$T/judge-claim/decisions.json"
: > "$T/claude.log"; FAKE_CLAUDE_GROOM="$T/judge-claim" groom acme >/dev/null 2>&1
assert_contains "claim age: after the flag, the judge still sees 30 days (release list)" "$(jl "a[-1]")" "CLAIMS: acme-3 30d"
assert_eq "claim age: unflagged" "$(sfield ra acme-3 labels)" "['wave:1']"
assert_eq "claim age: once unflagged, wb-backlog still shows its idle days" "$(idle3)" "$want"
: > "$T/claude.log"; FAKE_CLAUDE_GROOM="$T/judge-claim" groom acme >/dev/null 2>&1
assert_contains "claim age: and so does the next week's judge" "$(jl "a[-1]")" "CLAIMS: acme-3 30d"

# the backlog: wb-groom writes every live bead, one line each, into the judge's dir, so a store
# whose `bd list --json` is too big to read is still judged whole; a run that can't show it
# read all of it is partial, and partial applies nothing unattended
assert_eq "backlog: one line per live bead, header and end marker; tabs and newlines in a title are spaces" \
  "$(py "import io, sys
beads = {'a-2': {'id': 'a-2', 'title': 'Two\there\nnow', 'status': 'open', 'priority': 2, 'labels': ['wave:1', 'x'], 'updated_at': '2026-10-20T08:00:00Z'},
         'a-1': {'id': 'a-1', 'title': 'One', 'status': 'blocked', 'priority': 1, 'labels': [], 'updated_at': '2026-10-01T00:00:00Z'},
         'a-3': {'id': 'a-3', 'title': 'Gone', 'status': 'closed', 'priority': 0, 'labels': []},
         'a-4': {'id': 'a-4', 'title': 'Older P2', 'status': 'deferred', 'priority': 2, 'updated_at': '2026-09-01T00:00:00Z'}}
print(g.write_backlog('$T/backlog.tsv', beads, 'tok123')); sys.stdout.write(open('$T/backlog.tsv').read())")" \
  "3
# id	status	priority	updated	labels	title
a-1	blocked	P1	2026-10-01	-	One
a-2	open	P2	2026-10-20	wave:1,x	Two here now
a-4	deferred	P2	2026-09-01	-	Older P2
# end tok123 3 beads"
cov() { py "import json; d = json.loads('''$1'''); b = {k: {'id': k, 'status': s, 'labels': l} for k, s, l in (('a-1', 'open', ['wave:1']), ('a-2', 'open', ['wave:2']), ('a-3', 'in_progress', ['wave:1']), ('a-4', 'open', []))}
print(g.backlog_gaps(d, b, {'end': 'tok', 'beads': 4}))"; }
assert_eq "coverage: the marker and count echoed, no sprint: no gaps" "$(cov '{"backlog":{"end":"tok","beads":4}}')" "[]"
assert_contains "coverage: no backlog field is a gap" "$(cov '{}')" "did not confirm it read the whole backlog"
assert_contains "coverage: a wrong marker is a gap" "$(cov '{"backlog":{"end":"nope","beads":4}}')" "end marker does not match"
assert_contains "coverage: a wrong count is a gap" "$(cov '{"backlog":{"end":"tok","beads":3}}')" "3 beads, not 4"
assert_eq "coverage: every unclaimed wave bead named in now, next or leaving: no gaps" \
  "$(cov '{"backlog":{"end":"tok","beads":4},"sprint":{"now":[{"id":"a-1"}],"leaving":[{"id":"a-2"}]}}')" "[]"
assert_contains "coverage: a wave bead the sprint leaves out is a gap (claimed ones are not)" \
  "$(cov '{"backlog":{"end":"tok","beads":4},"sprint":{"now":[{"id":"a-1"}],"next":[]}}')" "sprint leaves out a-2 "
assert_eq "coverage: a wave whose section the judge left out is not checked (apply leaves it alone)" \
  "$(cov '{"backlog":{"end":"tok","beads":4},"sprint":{"now":[{"id":"a-1"}]}}')" "[]"
assert_not_contains "... a claimed bead is not named" "$(cov '{"backlog":{"end":"tok","beads":4},"sprint":{"now":[{"id":"a-1"}]}}')" "a-3"

reset_stores; rm -rf "$G"; : > "$T/bd.log"; : > "$T/claude.log"
groom acme >/dev/null 2>&1; rc=$?; R="$(newest acme)"
assert_eq "backlog: the run writes it in the judge's dir, every live bead and the end line" \
  "$rc $(grep -vc '^#' "$R/judge/backlog.tsv") $(tail -1 "$R/judge/backlog.tsv" | cut -d' ' -f1,2,4,5)" "0 13 # end 13 beads"
assert_eq "backlog: inputs.json keeps its marker and count (the judge can't write there)" \
  "$(python3 -c "import json; b = json.load(open('$R/inputs.json'))['backlog']; print(b['beads'], b['end'] == open('$R/judge/backlog.tsv').read().split()[-3])")" "13 True"
assert_contains "backlog: the prompt names the file" "$(jl "a[-1]")" "$R/judge/backlog.tsv"
assert_eq "backlog: a run that read it all is not partial, and applies" "$(ls "$R/partial" 2>/dev/null)$(writes)" "2"
assert_contains "backlog: the summary says how many live beads the judge read" "$(cat "$R/summary.md")" "The judge read all 13 live beads (backlog.tsv to its end marker)"
assert_eq "backlog: two runs get different markers" \
  "$(groom acme >/dev/null 2>&1; tail -1 "$(newest acme)/judge/backlog.tsv" | cut -d' ' -f3 | grep -c "$(tail -1 "$R/judge/backlog.tsv" | cut -d' ' -f3)")" "0"
for how in skip wrong; do
  reset_stores; rm -rf "$G"; : > "$T/bd.log"
  FAKE_CLAUDE_BACKLOG=$how groom acme >/dev/null 2>"$T/err"; rc=$?; R="$(newest acme)"
  assert_eq "partial ($how): exit 0, nothing written" "$rc $(writes)" "0 0"
  assert_eq "partial ($how): the summary leads with it" "$(head -1 "$R/summary.md" | cut -c1-17)" "partial grooming:"
  assert_contains "partial ($how): ... and says nothing was applied unattended" "$(head -1 "$R/summary.md")" "nothing was applied unattended; every change waits for review"
  assert_eq "partial ($how): the ops wait as proposals, saying why" \
    "$(python3 -c "import json; print(sorted({p['reason'] for p in json.load(open('$R/proposals.json'))}))")" "['backlog not fully read']"
  assert_eq "partial ($how): the run dir records it" "$(test -s "$R/partial" && echo yes)" "yes"
  assert_contains "partial ($how): the summary says the read is unconfirmed" "$(cat "$R/summary.md")" "The judge did not show it read all 13 live beads"
  assert_eq "partial ($how): status says so on the review line" "$("$WG" status acme | grep '^review' | cut -f1,4)" "review	partial"
done
reset_stores; rm -rf "$G"; : > "$T/bd.log"; mkdir -p "$T/judge-sprint"; printf '# g\n' > "$T/judge-sprint/summary.md"
printf '%s' '{"sprint":{"now":[{"id":"acme-1","why":"g1","protected":false}],"leaving":[{"id":"acme-4","why":"no goal","protected":false}]}}' > "$T/judge-sprint/decisions.json"
FAKE_CLAUDE_GROOM="$T/judge-sprint" groom acme >/dev/null 2>&1; R="$(newest acme)"
assert_eq "partial (sprint): wave beads it left out make the run partial; nothing written" "$(writes) $(test -s "$R/partial" && echo yes)" "0 yes"
assert_contains "partial (sprint): the summary names them" "$(head -1 "$R/summary.md")" "sprint leaves out acme-5, acme-8 "
assert_contains "partial (sprint): the left-out beads are not judged, not removed" "$(cat "$R/summary.md")" "acme-5: not judged (named in none of now, next, leaving); keeps wave:1"
assert_eq "partial (sprint): no proposal removes them" "$(python3 -c "import json; print([p['id'] for p in json.load(open('$R/proposals.json')) if p['kind'] == 'unwave' and p['id'] in ('acme-5', 'acme-8')])")" "[]"
rm -rf "$G"

# the prompt teaches the decisions.json shape and the plan inputs
GP="$(cat "$REPO/prompts/groom.txt" 2>/dev/null)"
for w in '"leaving"' '"attention"' '"protected"' goals.md protected.md calendar.md sources.md \
         '{backlog}' '"backlog": {"end"' '{bd} show <id> --json' 'when unsure' 'within 14 days'; do
  assert_contains "prompt: mentions $w" "$GP" "$w"
done
for w in evidence.md '"challenge"' '"hurts"' '"stop"' 'recheck' 'no number' 'WHAT HURTS MOST' 'YOUR GOALS' 'STOP OR SHRINK' 'A BETTER WAY'; do
  assert_contains "prompt: the challenge: $w" "$GP" "$w"
done
assert_contains "prompt: the challenge tests the numbered goals, not standing obligations" "$GP" "only the numbered goals"
RV="$(cat "$REPO/prompts/review.txt")"
assert_contains "review prompt: asks what the owner has heard" "$RV" "What have you heard or felt since last time?"
assert_contains "review prompt: ... and keeps it in the plan" "$RV" "{plan}/evidence.md"
assert_eq "review prompt: ... before it shows the judge's answer" "$(printf '%s' "$RV" | python3 -c 'import sys; t = sys.stdin.read(); print(-1 < t.find("heard or felt") < t.find("what hurts most"))')" "True"
assert_contains "review prompt: a goal changes only on a yes" "$RV" "only when I say yes"
assert_contains "strategy prompt: reads evidence.md" "$(cat "$REPO/prompts/strategy.txt")" "evidence.md"
assert_contains "plan template: evidence.md has both lists" "$(cat "$REPO/lib/plan-templates/evidence.md" 2>/dev/null | tr '\n' ' ')" "## Heard"
assert_contains "plan template: ... and what was turned down" "$(cat "$REPO/lib/plan-templates/evidence.md" 2>/dev/null)" "## Decided"
assert_not_contains "prompt: no unqualified bd call" "$GP" '`bd list'
assert_not_contains "prompt: no bd --readonly call (bd itself is refused)" "$GP" '`bd --readonly'

# --- the judge's bd script ---
# cx ARGS…: check() on ARGS, "ok <argv>" or "refused"
cx() { PYTHONPATH="$PL" python3 -c 'import sys, wb_judge_bd as w
try: print("ok", " ".join(w.check(sys.argv[1:])))
except w.Refused: print("refused")' "$@"; }
assert_eq "bd script: list -n 0 --json" "$(cx list -n 0 --json)" "ok list -n 0 --json"
assert_eq "bd script: list --all" "$(cx list --all -n 0 --json)" "ok list --all -n 0 --json"
assert_eq "bd script: show several ids" "$(cx show acme-1 acme-2.3 --json)" "ok show acme-1 acme-2.3 --json"
assert_eq "bd script: ready" "$(cx ready -n 5 --json)" "ok ready -n 5 --json"
assert_eq "bd script: dep tree" "$(cx dep tree acme-1)" "ok dep tree acme-1"
assert_eq "bd script: children" "$(cx children acme-1 --json)" "ok children acme-1 --json"
assert_eq "bd script: an id with a trailing newline is refused" "$(cx show $'acme-1\n')" "refused"
assert_eq "bd script: a number with a trailing newline is refused" "$(cx list -n $'5\n')" "refused"
for bad in "list --profile" "list --db /x" "list -C /x" "list --directory=/x" "list --global" "list --readonly=false" \
           "list --dolt-auto-commit=on" "list --sandbox=false" "--profile list" "update acme-1 -p 1" "close acme-1" \
           "show" "show --all" "show -x" "show ../x" "show /etc/passwd" "list acme-1" "list -n" "list -n x" \
           "dep add acme-1 acme-2" "dep tree" "children" "children a b" "sql select" "list --json=x"; do
  assert_eq "bd script refuses: $bad" "$(cx $bad)" "refused"
done
# the script itself: a recording bd, called from elsewhere with hostile env; it runs in the root
cat > "$T/recbd" <<EOF
#!/bin/sh
printf '%s|%s|%s\n' "\$PWD" "\$*" "\$(env | cut -d= -f1 | sort | tr '\n' ' ')" >> "$T/recbd.log"
EOF
chmod +x "$T/recbd"; mkdir -p "$T/wrun"; : > "$T/recbd.log"
WS="$(PYTHONPATH="$PL" python3 -c "import wb_groom; print(wb_groom.write_judge_bd('$T/wrun', '$T/ra', '$T/recbd'))")"
(cd / && GITHUB_TOKEN=x BEADS_DIR=/tmp PYTHONPATH=/tmp "$WS" list -n 0 --json)
assert_eq "bd script: execs bd --readonly --sandbox in the space root" "$(cut -d'|' -f1-2 "$T/recbd.log")" "$(cd "$T/ra" && pwd -P)|--readonly --sandbox list -n 0 --json"
assert_not_contains "bd script: none of the caller's env reaches bd" "$(cut -d'|' -f3 "$T/recbd.log")" "GITHUB_TOKEN"
assert_not_contains "bd script: ... not BEADS_DIR" "$(cut -d'|' -f3 "$T/recbd.log")" "BEADS_DIR"
"$WS" list --profile 2>"$T/err"; rc=$?
assert_eq "bd script: a refused call exits 2 and runs no bd" "$rc $(wc -l < "$T/recbd.log" | tr -d ' ')" "2 1"
assert_contains "... and says what is allowed" "$(cat "$T/err")" "refused: '--profile' is not allowed"

# --- --all goes on past a space that crashes ---
cat > "$T/crash.py" <<'PYX'
import importlib.machinery, importlib.util, sys
spec = importlib.util.spec_from_loader("wg", importlib.machinery.SourceFileLoader("wg", sys.argv[1]))
wg = importlib.util.module_from_spec(spec); spec.loader.exec_module(wg)
real = wg.groom_space
def groom_space(space):
    if space["label"] == "acme":
        raise RuntimeError("boom")
    return real(space)
wg.groom_space = groom_space
sys.exit(wg.cmd_run("--all"))
PYX
export FAKE_BD_STATEFUL=1 FAKE_BD_LOG="$T/bd.log" FAKE_CLAUDE_GROOM="$T/judge" WORKBENCH_CONFIG="$T/spaces.toml" WB_GROOM_DIR="$G" WB_PLANS_DIR="$P"
reset_stores; rm -rf "$G"
python3 "$T/crash.py" "$WG" >/dev/null 2>"$T/err"; rc=$?
assert_eq "--all: a crashing space exits 1" "$rc" "1"
assert_contains "--all: names the crash" "$(cat "$T/err")" "acme: crashed: RuntimeError: boom"
assert_contains "--all: counts it failed" "$(cat "$T/err")" "failed: acme (crashed)"
assert_eq "--all: the next space still ran" "$(ls "$G" | tr '\n' ' ')" "beta "

# --- shared remote: a remote that can't be reached is said, not skipped ---
git -C "$T/rb" init -q 2>/dev/null; git -C "$T/rb" remote add origin "$T/no-such-remote.git"
groom beta >/dev/null 2>&1
assert_contains "remote: an unreachable remote says it couldn't check" "$(cat "$(newest beta)/summary.md")" "Could not check whether this store syncs to a shared remote"
assert_eq "remote: a repo's core.sshCommand is left to git" \
  "$(git -C "$T/rb" config core.sshCommand 'ssh -i k'; python3 - "$WG" "$T/rb" <<'PYX'
import importlib.machinery, importlib.util, os, subprocess, sys
spec = importlib.util.spec_from_loader("wg", importlib.machinery.SourceFileLoader("wg", sys.argv[1]))
wg = importlib.util.module_from_spec(spec); spec.loader.exec_module(wg)
seen = []
real = subprocess.run
def run(*a, **k):
    seen.append(k.get("env", {}).get("GIT_SSH_COMMAND"))
    return real(*a, **k)
wg.subprocess.run = run
os.environ.pop("GIT_SSH_COMMAND", None)
wg.shared_remote(sys.argv[2])
print(seen[-1])
PYX
)" "None"

# --- status, reviewed, strategy (what the launcher shows and starts) ---
SG="$T/sg"; SP="$T/sp"; export WB_GROOM_DIR="$SG" WB_PLANS_DIR="$SP"
st() { "$WG" status "$@" 2>"$T/err"; }
assert_eq "status: no plan and no runs offers a first plan, exit 0" "$(st acme; echo "rc=$?")" "strategy	new
rc=0"
mkdir -p "$SG/acme/20261010-0600" "$SG/acme/20261017-0600"; : > "$SG/acme/.lock"; mkdir -p "$SG/acme/notes"; : > "$SG/acme/20261024-0600"
assert_eq "status: no plan, runs: strategy is due (missing plan); the newest unreviewed run, one more waiting" "$(st acme)" \
  "review	$SG/acme/20261017-0600	Sat	1 waiting
strategy	due"
mkdir -p "$SP/acme"; cp "$FX/plan/"* "$SP/acme/"
assert_eq "status: an ok plan adds no strategy line; .lock, files and non-run dirs are ignored" "$(st acme)" \
  "review	$SG/acme/20261017-0600	Sat	1 waiting"
: > "$SG/acme/20261017-0600/reviewed"
assert_eq "status: reviewed runs are skipped, no waiting count for one" "$(st acme)" "review	$SG/acme/20261010-0600	Sat"
: > "$SG/acme/20261010-0600/reviewed"
assert_eq "status: all reviewed shows nothing" "$(st acme)" ""
mkdir -p "$SG/acme/20261020-0600-02" "$SG/acme/20261020-0600"
assert_eq "status: -02 sorts after its minute; weekday from the run id" "$(st acme)" "review	$SG/acme/20261020-0600-02	Tue	1 waiting"
rm -rf "$SG/acme/20261020-0600-02" "$SG/acme/20261020-0600"
assert_eq "status: plan 31 days old is due" "$(WB_TODAY=2026-11-10 st acme)" "strategy	due"
assert_eq "status: plan 60 days old is stale: due" "$(WB_TODAY=2026-12-09 st acme)" "strategy	due"
rm -rf "$SG/acme"; mkdir -p "$SG/acme"
assert_eq "status: a due plan with no runs is still due (the date is the clock)" "$(WB_TODAY=2026-11-10 st acme)" "strategy	due"
rm -rf "$SP/acme"; mkdir -p "$SP/acme"; printf '# Goals\ndate: YYYY-MM-DD\n' > "$SP/acme/goals.md"
assert_eq "status: an unedited template plan with no runs still offers a first plan" "$(st acme)" "strategy	new"
mkdir -p "$SG/acme/20261017-0600"
assert_contains "status: an unedited template plan with runs is due" "$(st acme)" "strategy	due"
assert_eq "status: always exit 0, even for an unknown label" "$(st nope/../x; echo $?)" "0"

# failed: a run that stopped with nothing applied (summary.md, no decisions.json) has nothing to review
rm -rf "$SG/acme"; mkdir -p "$SG/acme/20261024-0600" "$SG/acme/20261031-0700"; cp "$FX/plan/"* "$SP/acme/"
: > "$SG/acme/20261024-0600/summary.md"; : > "$SG/acme/20261024-0600/decisions.json"
printf 'the judge failed (exit 1)\n' > "$SG/acme/20261031-0700/summary.md"
assert_eq "failed: the newest run failed: a failed line, and the good run is still to review" "$(st acme)" \
  "failed	$SG/acme/20261031-0700	Sat
review	$SG/acme/20261024-0600	Sat"
printf '{"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate: OAuth session expired and could not be refreshed"}' \
  > "$SG/acme/20261031-0700/judge.json"
assert_contains "failed: an expired login is named" "$(st acme)" "failed	$SG/acme/20261031-0700	Sat	login"
printf '{"is_error":false,"result":"OAuth notes done"}' > "$SG/acme/20261031-0700/judge.json"
assert_contains "failed: login only from a judge error" "$(st acme)" "failed	$SG/acme/20261031-0700	Sat
"
printf '{"is_err' > "$SG/acme/20261031-0700/judge.json"
assert_contains "failed: a cut-off judge.json is just failed" "$(st acme)" "failed	$SG/acme/20261031-0700	Sat
"
mkdir -p "$SG/acme/20261104-0817"; : > "$SG/acme/20261104-0817/summary.md"; : > "$SG/acme/20261104-0817/decisions.json"
assert_eq "failed: a newer good run supersedes it, and it isn't counted as waiting" "$(st acme)" \
  "review	$SG/acme/20261104-0817	Wed	1 waiting"
: > "$SG/acme/20261104-0817/reviewed"; : > "$SG/acme/20261024-0600/reviewed"
assert_eq "failed: an older failed run never becomes the run to review" "$(st acme)" ""
mkdir -p "$SG/acme/20261105-0900"
assert_eq "failed: a run still going (no summary yet) is not failed" "$(st acme)" "review	$SG/acme/20261105-0900	Thu"
rm -rf "$SG/acme/20261105-0900"; : > "$SG/acme/20261104-0817/reviewed"
mkdir -p "$SG/acme/20261107-0600"; : > "$SG/acme/20261107-0600/summary.md"; : > "$SG/acme/20261107-0600/reviewed"
assert_eq "failed: one marked reviewed shows nothing" "$(st acme)" ""
mkdir -p "$SG/acme/20261114-0600" "$SG/acme/20261121-0600"; : > "$SG/acme/20261121-0600/partial"
assert_eq "partial: on the review line, after the waiting count" "$(st acme)" "review	$SG/acme/20261121-0600	Sat	1 waiting	partial"
: > "$SG/acme/20261121-0600/reviewed"
assert_eq "partial: only the run to review's own" "$(st acme)" "review	$SG/acme/20261114-0600	Sat"
rm -rf "$SG/acme"; mkdir -p "$SG/acme/20261017-0600"  # as the tests above left it

# missed: the Saturday run left no run dir (it failed before making one, or never started)
MG="$T/mg"; MP="$T/mp"; MA="$T/agents"; mkdir -p "$MG/acme/20261010-0600" "$MP/acme" "$MA"
cp "$FX/plan/"* "$MP/acme/"; : > "$MG/acme/20261010-0600/reviewed"
mst() { WB_GROOM_DIR="$MG" WB_PLANS_DIR="$MP" WB_LAUNCH_AGENTS_DIR="$MA" st "$@"; }
assert_eq "missed: no schedule installed (--no-schedule) says nothing" "$(mst acme)" ""
: > "$MA/workbench.groom.plist"
assert_eq "missed: newest run before last Saturday (Oct 17) is a missed run" "$(mst acme)" "missed	2026-10-17"
mkdir -p "$MG/acme/20261017-0700"; : > "$MG/acme/20261017-0700/reviewed"
assert_eq "missed: a run on that Saturday (any hour) is not missed" "$(mst acme)" ""
rm -rf "$MG/acme/20261017-0700"; mkdir -p "$MG/acme/20261020-0900-02"; : > "$MG/acme/20261020-0900-02/reviewed"
assert_eq "missed: a run by hand since then covers it" "$(mst acme)" ""
rm -rf "$MG/acme/20261020-0900-02"
assert_eq "missed: on Saturday itself the run may not have happened yet" "$(WB_TODAY=2026-10-17 mst acme)" ""
assert_eq "missed: the day after, it has" "$(WB_TODAY=2026-10-18 mst acme)" "missed	2026-10-17"
assert_eq "missed: two weeks on names the latest Saturday" "$(WB_TODAY=2026-10-31 mst acme)" "missed	2026-10-24"
rm -f "$MG/acme/20261010-0600/reviewed"
assert_eq "missed: before review and strategy" "$(WB_TODAY=2026-11-20 mst acme)" "missed	2026-11-14
review	$MG/acme/20261010-0600	Sat
strategy	due"
: > "$MG/acme/20261010-0600/reviewed"
rm -rf "$MP/acme"
assert_eq "missed: a space with no plan dir is not in run --all" "$(mst acme | grep -c '^missed')" "0"
mkdir -p "$MP/acme"; cp "$FX/plan/"* "$MP/acme/"; rm -rf "$MG/acme"; mkdir -p "$MG/acme"
assert_eq "missed: a space never groomed says nothing (its plan may postdate the run)" "$(mst acme)" ""

# goal: what the work screen's header says of the plan
GP="$T/goal-plans"; GG="$T/goal-groom"; GA="$T/goal-agents"; mkdir -p "$GP/acme" "$GG/acme" "$GA"
goal() { WB_PLANS_DIR="$GP" WB_GROOM_DIR="$GG" WB_LAUNCH_AGENTS_DIR="$GA" WB_TODAY="${DAY:-2026-12-22}" "$WG" goal "$@" 2>&1; }
cat > "$GP/acme/goals.md" <<'EOF'
# Goals (Acme)

date: 2026-12-21

## Goals this month (in your words)
Done when: by the end of January every order ships by its
promised date, and **nobody** has to ask.

1. Orders ship on time (acme-1).

## Not goals this month
1. Redesigning the storefront.
EOF
assert_eq "goal: the Done when paragraph, wrapped, then the dates; never groomed" "$(goal acme 40)" \
"goal: by the end of January every order
      ships by its promised date, and
      nobody has to ask.
goals set Mon 21 Dec · not groomed yet"
: > "$GA/workbench.groom.plist"
assert_eq "goal: scheduled, the next Saturday" "$(goal acme 90 | tail -1)" "goals set Mon 21 Dec · not groomed yet · next grooming Sat 26 Dec"
mkdir -p "$GG/acme/20261219-0600" "$GG/acme/20261220-0900"
: > "$GG/acme/20261219-0600/summary.md"; : > "$GG/acme/20261219-0600/decisions.json"; : > "$GG/acme/20261220-0900/summary.md"
assert_contains "goal: the last grooming, a failed run not counted" "$(goal acme 90)" "· groomed Sat 19 Dec · next grooming Sat 26 Dec"
assert_contains "goal: on Saturday before the run, next is today" "$(DAY=2026-12-26 goal acme 90)" "next grooming Sat 26 Dec"
mkdir -p "$GG/acme/20261226-0600"; : > "$GG/acme/20261226-0600/summary.md"; : > "$GG/acme/20261226-0600/decisions.json"
assert_contains "goal: ... and after it, a week on" "$(DAY=2026-12-26 goal acme 90)" "groomed Sat 26 Dec · next grooming Sat 2 Jan"
printf 'date: 2026-12-21\n## Goals this month\n1. Orders ship on time: every one\n   by its date (acme-1).\n2. **Books match.** Each month.\n\n## Not goals this month\n1. Redesign\n' > "$GP/acme/goals.md"
assert_eq "goal: no Done when, each goal's name" "$(goal acme 90 | head -1)" "goals: Orders ship on time · Books match"
printf 'date: 2026-12-21\n## Goals\nDone when: %s\n' "$(printf 'word %.0s' {1..80})" > "$GP/acme/goals.md"
assert_eq "goal: at most three lines, then the dates" "$(goal acme 40 | wc -l | tr -d ' ') $(goal acme 40 | sed -n 3p | grep -c '…$')" "4 1"
cp "$REPO/lib/plan-templates/goals.md" "$GP/acme/goals.md"
assert_eq "goal: a template never dated says nothing" "$(goal acme; echo "rc=$?")" "rc=0"
printf 'date: 2026-12-21\nno goals here\n' > "$GP/acme/goals.md"
assert_eq "goal: a dated plan with no goals in it says nothing" "$(goal acme; echo "rc=$?")" "rc=0"
printf '\xff\xfe' > "$GP/acme/goals.md"
assert_eq "goal: an unreadable plan says nothing" "$(goal acme; echo "rc=$?")" "rc=0"
assert_eq "goal: no plan says nothing" "$(goal nope; echo "rc=$?")" "rc=0"
strat="$(cat "$REPO/prompts/strategy.txt")"
assert_contains "strategy prompt: labels this week's beads" "$strat" "--add-label wave:1"
assert_contains "strategy prompt: ... and up next" "$strat" "wave:2"

"$WG" reviewed "$SG/acme/20261017-0600" >"$T/out" 2>"$T/err"; assert_eq "reviewed: exit 0" "$?" "0"
assert_eq "reviewed: writes the date" "$(cat "$SG/acme/20261017-0600/reviewed")" "$(date +%Y-%m-%d)"
assert_eq "reviewed: the run is no longer offered" "$(st acme | grep -c '^review')" "0"
"$WG" reviewed "$SG/acme/20261017-0600" >/dev/null 2>&1; assert_eq "reviewed: twice is fine" "$?" "0"
"$WG" reviewed "$SG/acme/nope" >/dev/null 2>"$T/err"; assert_eq "reviewed: a missing run dir exits 2" "$?" "2"
assert_contains "reviewed: ... and says so" "$(cat "$T/err")" "no run directory"
"$WG" reviewed >/dev/null 2>&1; assert_eq "reviewed: no argument is usage" "$?" "2"

rm -rf "$SP"
out="$("$WG" strategy acme 2>"$T/err")"; rc=$?
assert_eq "strategy: exit 0 and prints the plan dir" "$rc $out" "0 $SP/acme"
assert_eq "strategy: makes the five plan files from the templates" "$(ls "$SP/acme" | tr '\n' ' ')" "calendar.md evidence.md goals.md protected.md sources.md "
assert_eq "strategy: a fresh plan reads as missing (its date is a placeholder)" \
  "$(py "import datetime; p = g.read_plan('$SP/acme'); print(p.goals_date, g.plan_state(p, datetime.date(2026,10,23)))")" "None missing"
assert_eq "strategy: the template's calendar dates are far in the future (never due soon)" \
  "$(grep -Eo '[0-9]{4}-[0-9]{2}-[0-9]{2}' "$SP/acme/calendar.md" | cut -c1-2 | sort -u | tr -d '\n')" "20"
assert_not_contains "strategy: ... 2099, not a near year" "$(grep -Eo '[0-9]{4}-' "$SP/acme/calendar.md")" "2026"
assert_contains "strategy: the template carries a labels line" "$(cat "$SP/acme/protected.md")" "labels:"
assert_contains "strategy: the template carries the sprint line" "$(cat "$SP/acme/goals.md")" "sprint:"
printf 'my goals\ndate: 2026-10-20\n' > "$SP/acme/goals.md"
out="$("$WG" strategy acme)"
assert_eq "strategy: idempotent; prints the same path and keeps edits" "$out $(head -1 "$SP/acme/goals.md")" "$SP/acme my goals"
rm "$SP/acme/calendar.md"; "$WG" strategy acme >/dev/null
assert_eq "strategy: a deleted file is not brought back over the user's plan" "$(ls "$SP/acme" | tr '\n' ' ')" "evidence.md goals.md protected.md sources.md "
"$WG" strategy nope >/dev/null 2>"$T/err"; assert_eq "strategy: an unknown space exits 2" "$?" "2"
assert_contains "strategy: ... and says so" "$(cat "$T/err")" "no space named nope"
assert_eq "strategy: nothing made for an unknown space" "$(ls "$SP" | tr '\n' ' ')" "acme "
export WB_GROOM_DIR="$G" WB_PLANS_DIR="$P"

unset FAKE_BD_STATEFUL FAKE_BD_LOG FAKE_CLAUDE_GROOM FAKE_CLAUDE_LOG WORKBENCH_CONFIG WB_GROOM_DIR WB_PLANS_DIR

finish
