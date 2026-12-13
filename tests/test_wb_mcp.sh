#!/usr/bin/env bash
# wb-mcp: the Claude Desktop connection (spec: docs/specs/2026-11-17-plan-in-claude-design.md)
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
MCP="$REPO/bin/wb-mcp"; FX="$REPO/tests/fixtures/groom"
ME=11111111-aaaa-4aaa-8aaa-000000000001     # made-up accounts: the persona Desktop is signed in as
WORK=22222222-bbbb-4bbb-8bbb-000000000002   # and another one, on a space's own claude_config

FRESH=33333333-dddd-4ddd-8ddd-000000000003  # an account whose only space has no bead store yet
mkdir -p "$T/home" "$T/work-cfg" "$T/fresh-cfg" "$T/desktop" "$T/plans"
export HOME="$T/home"
printf '{"oauthAccount":{"accountUuid":"%s"}}' "$ME" > "$HOME/.claude.json"
printf '{"oauthAccount":{"accountUuid":"%s"}}' "$WORK" > "$T/work-cfg/.claude.json"
printf '{"oauthAccount":{"accountUuid":"%s"}}' "$FRESH" > "$T/fresh-cfg/.claude.json"
desktop_as() { printf '{"locale":"en","lastKnownAccountUuid":"%s"}' "$1" > "$T/desktop/config.json"; }
desktop_as "$ME"
cp -R "$FX/plan" "$T/plans/acme"
mkstore "$T/acme" "$T/other" "$T/work"; mkdir -p "$T/nostore"
reset_stores() {
  cat > "$T/acme/.beads/fake.json" <<'EOF'
[{"id":"acme-1","title":"Plain","status":"open","priority":2,"issue_type":"task","labels":[]},
 {"id":"acme-2","title":"Money","status":"open","priority":2,"issue_type":"task","labels":["ws:money"]},
 {"id":"acme-3","title":"An epic","status":"open","priority":1,"issue_type":"epic","labels":[],
  "description":"Why we want it.","design":"- 2026-10-01: CSV, not XML.","notes":"2026-10-02: who imports?"},
 {"id":"acme-4","title":"Done","status":"closed","priority":2,"issue_type":"task","labels":[],"parent":"acme-3",
  "close_reason":"shipped the CSV import"},
 {"id":"acme-4.1","title":"A subtask","status":"closed","priority":2,"issue_type":"task","labels":[],"parent":"acme-4",
  "close_reason":"mapped the columns"},
 {"id":"acme-6","title":"Closed epic","status":"closed","priority":2,"issue_type":"epic","labels":[]},
 {"id":"acme-5","title":"Shelved","status":"open","priority":3,"issue_type":"task","labels":["icebox"]}]
EOF
  printf '[{"id":"oth-1","title":"Other","status":"open","priority":2,"issue_type":"task","labels":[]}]' > "$T/other/.beads/fake.json"
  printf '[{"id":"wk-1","title":"Work secret","status":"open","priority":2,"issue_type":"task","labels":[]}]' > "$T/work/.beads/fake.json"
}
reset_stores
cat > "$T/spaces.toml" <<EOF
[[space]]
name = "acme"
root = "$T/acme"
beads = true
[[space]]
name = "other"
root = "$T/other"
group = "Personal"
[[space]]
name = "work"
root = "$T/work"
claude_config = "$T/work-cfg"
[[space]]
name = "nostore"
root = "$T/nostore"
claude_config = "$T/fresh-cfg"
EOF
export WORKBENCH_CONFIG="$T/spaces.toml" WB_PLANS_DIR="$T/plans" WB_DESKTOP_DIR="$T/desktop" WB_TODAY=2026-10-23
export FAKE_BD_STATEFUL=1 FAKE_BD_LOG="$T/bd.log"

# serve LINE…: each argument one message to the server; prints its stdout
serve() { printf '%s\n' "$@" | "$MCP" serve 2>"$T/err"; }
INIT='{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2099-01-01","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}'
# call TOOL ARGS-JSON: the tool's result as "ERR <text>" or "OK <text>"
call() {
  local a="${2:-}"; [ -n "$a" ] || a='{}'
  serve "$INIT" '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
    "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$a}}" |
    python3 -c 'import json,sys
for l in sys.stdin:
    m = json.loads(l)
    if m.get("id") != 7: continue
    if "error" in m: print("RPCERR", m["error"]["message"]); break
    r = m["result"]; print("ERR" if r.get("isError") else "OK", " ".join(c["text"] for c in r["content"]))'
}
field() { python3 -c "import json; b=[b for b in json.load(open('$T/$1/.beads/fake.json')) if b['id']=='$2']; print(b[0].get('$3', '') if b else 'NONE')"; }

# --- protocol ---
out="$(serve "$INIT")"
assert_eq "initialize echoes the client's protocol version and offers tools" \
  "$(printf '%s' "$out" | python3 -c 'import json,sys; r=json.load(sys.stdin)["result"]; print(r["protocolVersion"], "tools" in r["capabilities"], r["serverInfo"]["name"])')" \
  "2099-01-01 True workbench"
assert_eq "a notification gets no reply" "$(serve '{"jsonrpc":"2.0","method":"notifications/initialized"}')" ""
assert_eq "ping" "$(serve '{"jsonrpc":"2.0","id":3,"method":"ping"}')" '{"jsonrpc": "2.0", "id": 3, "result": {}}'
assert_contains "an unknown method is -32601" "$(serve '{"jsonrpc":"2.0","id":4,"method":"resources/list"}')" '"code": -32601'
assert_contains "a line that is not JSON is -32700" "$(serve 'not json')" '"code": -32700'
tools="$(serve '{"jsonrpc":"2.0","id":5,"method":"tools/list"}' | python3 -c 'import json,sys; print(" ".join(sorted(t["name"] for t in json.load(sys.stdin)["result"]["tools"])))')"
assert_eq "the tools" "$tools" "add_dependency create_bead create_space list_beads list_spaces pick_up_idea show_bead update_bead write_back_idea"

# --- persona ---
out="$(call list_spaces)"
assert_contains "list_spaces: a space on Desktop's account" "$out" '"acme"'
assert_contains "list_spaces: another one" "$out" '"other"'
assert_not_contains "list_spaces: not a space on another account" "$out" '"work"'
assert_not_contains "list_spaces: not a space with no store" "$out" '"nostore"'
assert_contains "list_spaces: the protected labels" "$out" 'ws:money'
assert_contains "list_spaces: protected.md itself, for Claude to apply its judgement part" "$out" 'Acme protected'
assert_contains "list_spaces: a space with no plan says everything is protected" "$out" 'no plan'
: > "$T/bd.log"
out="$(call list_beads '{"space":"work"}')"
assert_contains "a space on another account is refused" "$out" "ERR"
assert_contains "... naming the ones it can use" "$out" "acme, other"
assert_eq "... without running bd there" "$(cat "$T/bd.log")" ""
desktop_as "$WORK"
assert_contains "signed in as the other account, only its spaces" "$(call list_spaces)" '"work"'
assert_contains "... and the first persona's are refused" "$(call list_beads '{"space":"acme"}')" "ERR"
desktop_as 99999999-cccc-4ccc-8ccc-000000000009
out="$(call list_spaces)"
assert_contains "an account no space uses: refused" "$out" "ERR"
assert_contains "... saying how to fix it" "$out" "claude_config"
rm "$T/desktop/config.json"
assert_contains "Desktop's account unknown: refused" "$(call list_spaces)" "ERR"
desktop_as "$ME"

# --- reads ---
out="$(call list_beads '{"space":"acme"}')"
assert_contains "list_beads: open beads" "$out" '"acme-1"'
assert_not_contains "list_beads: closed ones only when asked" "$out" '"acme-4"'
assert_contains "list_beads: include_closed" "$(call list_beads '{"space":"acme","include_closed":true}')" '"acme-4"'
assert_contains "show_bead" "$(call show_bead '{"space":"acme","id":"acme-2"}')" '"Money"'
assert_contains "show_bead: an id from another store is refused" "$(call show_bead '{"space":"acme","id":"oth-1"}')" "ERR"
assert_contains "a missing argument is a tool error" "$(call show_bead '{"space":"acme"}')" "ERR"

# --- writes ---
out="$(call create_bead '{"space":"acme","title":"Child task","parent":"acme-3","type":"task","priority":2,"description":"why"}')"
assert_contains "create_bead under an epic" "$out" "acme-3.2"
assert_eq "... in the store, with its parent" "$(field acme acme-3.2 parent)" "acme-3"
out="$(call create_bead '{"space":"acme","title":"x","parent":"oth-1"}')"
assert_contains "create_bead: a parent from another store is refused" "$out" "ERR"
assert_contains "create_bead: grooming's labels are refused" "$(call create_bead '{"space":"acme","title":"x","labels":["wave:1"]}')" "ERR"
assert_contains "create_bead: a bad type is refused" "$(call create_bead '{"space":"acme","title":"x","type":"molecule"}')" "ERR"
assert_contains "create_bead: a label with a comma is refused" "$(call create_bead '{"space":"acme","title":"x","labels":["a,b"]}')" "ERR"

assert_contains "update: append notes to a protected bead" "$(call update_bead '{"space":"acme","id":"acme-2","append_notes":"talked it through"}')" "OK"
assert_eq "... written" "$(field acme acme-2 notes)" "talked it through"
out="$(call update_bead '{"space":"acme","id":"acme-2","priority":3}')"
assert_contains "update: lowering a protected bead's priority is refused" "$out" "ERR"
assert_contains "... saying it is protected" "$out" "protected"
assert_eq "... unchanged" "$(field acme acme-2 priority)" "2"
assert_contains "update: raising it is fine" "$(call update_bead '{"space":"acme","id":"acme-2","priority":1}')" "OK"
assert_eq "... written" "$(field acme acme-2 priority)" "1"
assert_contains "update: dropping a protected label is refused" "$(call update_bead '{"space":"acme","id":"acme-2","remove_labels":["ws:money"]}')" "ERR"
assert_contains "update: an unprotected bead's priority can drop" "$(call update_bead '{"space":"acme","id":"acme-1","priority":4,"title":"Plainer","add_labels":["docs"]}')" "OK"
assert_eq "... title" "$(field acme acme-1 title)" "Plainer"
assert_eq "... label" "$(field acme acme-1 labels)" "['docs']"
assert_contains "update: icebox is grooming's" "$(call update_bead '{"space":"acme","id":"acme-1","add_labels":["icebox"]}')" "ERR"
assert_contains "update: and so is taking it off" "$(call update_bead '{"space":"acme","id":"acme-5","remove_labels":["icebox"]}')" "ERR"
assert_contains "update: a closed bead is refused" "$(call update_bead '{"space":"acme","id":"acme-4","title":"x"}')" "ERR"
assert_contains "update: nothing to change is an error" "$(call update_bead '{"space":"acme","id":"acme-1"}')" "ERR"
assert_contains "update: reparent to another store refused" "$(call update_bead '{"space":"acme","id":"acme-1","parent":"oth-1"}')" "ERR"
out="$(call update_bead '{"space":"other","id":"oth-1","priority":3}')"
assert_contains "no plan: every bead is protected" "$out" "ERR"
assert_contains "... saying why" "$out" "plan"

assert_contains "add_dependency: a bead from another store is refused" "$(call add_dependency '{"space":"acme","id":"acme-1","depends_on":"oth-1"}')" "ERR"
assert_eq "... nothing written" "$(field acme acme-1 dependencies)" ""
assert_contains "add_dependency within the store" "$(call add_dependency '{"space":"acme","id":"acme-1","depends_on":"acme-3"}')" "OK"
assert_eq "... written" "$(field acme acme-1 dependencies)" "[{'issue_id': 'acme-1', 'depends_on_id': 'acme-3', 'type': 'blocks'}]"
assert_not_contains "nothing closes, claims or defers" "$(grep -E '^(close|undefer)|--status|-s |--claim|--defer' "$T/bd.log")" "acme"

# --- an idea travels in its epic (wb-kvx.24.3): the chat picks it up and writes back what changed
out="$(call pick_up_idea '{"space":"acme","id":"acme-3"}')"
assert_contains "pick_up_idea: the epic's why" "$out" '"why": "Why we want it."'
assert_contains "pick_up_idea: its decisions" "$out" 'CSV, not XML.'
assert_contains "pick_up_idea: its open questions and notes" "$out" 'who imports?'
assert_contains "pick_up_idea: what Claude Code closed since, with the close reason" "$out" 'shipped the CSV import'
assert_contains "pick_up_idea: its open children" "$out" '"acme-3.2"'
assert_contains "pick_up_idea: subtasks too (epic, task, subtask), with their close reasons" "$out" 'mapped the columns'
assert_contains "... each saying its parent" "$out" '"parent": "acme-4"'
assert_not_contains "... and nothing outside the epic" "$out" '"acme-1"'
assert_contains "pick_up_idea: how to write back" "$out" 'write_back_idea'
assert_contains "pick_up_idea: a bead in the epic picks up its epic" "$(call pick_up_idea '{"space":"acme","id":"acme-3.2"}')" '"epic": "acme-3"'
out="$(call pick_up_idea '{"space":"acme","id":"acme-1"}')"
assert_contains "pick_up_idea: a bead with no epic is refused" "$out" "ERR"
assert_contains "... saying how to start one" "$out" "epic"
assert_contains "pick_up_idea: an id from another store is refused" "$(call pick_up_idea '{"space":"acme","id":"oth-1"}')" "ERR"

out="$(call write_back_idea '{"space":"acme","id":"acme-3.2","decisions":["Import nightly."],"open_questions":["Who owns the mapping?","And refunds?"]}')"
assert_contains "write_back_idea: writes to the bead's epic" "$out" "to epic acme-3;"
assert_eq "... a decision is added, dated, keeping the ones Claude Code wrote" "$(field acme acme-3 design)" "- 2026-10-01: CSV, not XML.
- 2026-10-23: Import nightly."
assert_eq "... open questions appended, dated" "$(field acme acme-3 notes)" "2026-10-02: who imports?
2026-10-23: Who owns the mapping?
2026-10-23: And refunds?"
assert_contains "write_back_idea: the why can be rewritten" "$(call write_back_idea '{"space":"acme","id":"acme-3","why":"A sharper why."}')" "OK"
assert_eq "... written" "$(field acme acme-3 description)" "A sharper why."
assert_contains "write_back_idea: nothing to write is an error" "$(call write_back_idea '{"space":"acme","id":"acme-3"}')" "ERR"
assert_contains "write_back_idea: an empty decision is refused" "$(call write_back_idea '{"space":"acme","id":"acme-3","decisions":[" "]}')" "ERR"
assert_contains "write_back_idea: a closed epic is refused" "$(call write_back_idea '{"space":"acme","id":"acme-6","decisions":["x"]}')" "ERR"
assert_contains "write_back_idea: no epic, refused" "$(call write_back_idea '{"space":"acme","id":"acme-1","decisions":["x"]}')" "ERR"
assert_not_contains "write_back_idea: still nothing closes, claims or defers" "$(grep -E '^(close|undefer)|--status|-s |--claim|--defer' "$T/bd.log")" "acme"
assert_contains "the server's instructions name the hand-off" "$(serve "$INIT")" "pick_up_idea"

# --- create_space (wb-kvx.24.2): a new project as a space, made by wb-new-space ---
# bd: init makes a store and commits, as the real one does; everything else goes to the fake
cat > "$T/bd-init" <<EOF
#!/bin/sh
if [ "\$1" = init ]; then
  [ -n "\${FAKE_INIT_RC:-}" ] && { echo "init broke"; exit "\$FAKE_INIT_RC"; }
  mkdir -p .beads && : > .beads/config.yaml && printf '[]' > .beads/fake.json
  printf '<!-- BEGIN BEADS -->\nbd block\n<!-- END BEADS -->\n' > CLAUDE.md
  git add -A && git commit -qm "bd init"; exit
fi
exec "$REPO/tests/fake/bd" "\$@"
EOF
chmod +x "$T/bd-init"
export WB_BD="$T/bd-init" WB_NEW_SPACE_PARENT="$T/dev"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
mkdir -p "$T/dev" "$T/notes" "$T/worknotes"
cat >> "$T/spaces.toml" <<EOF
[[space]]
name = "Notes"
glob = "$T/notes/*"
[[space]]
name = "Work notes"
glob = "$T/worknotes/*"
claude_config = "$T/work-cfg"
EOF
cp "$T/spaces.toml" "$T/spaces.before"
unchanged() { cmp -s "$T/spaces.toml" "$T/spaces.before" && ok "$1" || bad "$1: spaces.toml changed"; }
toml() { python3 -c "import tomllib; print([s for s in tomllib.load(open('$T/spaces.toml','rb'))['space'] if s['name']=='$1'])"; }

desktop_as "$FRESH"
assert_contains "an account whose spaces have no store yet sees none" "$(call list_spaces)" "ERR"
out="$(call create_space '{"kind":"tool","name":"Gadget"}')"
assert_contains "create_space: it can still make its first space" "$out" "OK"
assert_contains "... saying where" "$out" "$T/dev/Gadget"
if [ -d "$T/dev/Gadget/.git" ] && [ -d "$T/dev/Gadget/.beads" ]; then ok "... a folder with git and a backlog"; else bad "no folder, git or backlog"; fi
assert_contains "... on this account's claude_config" "$(toml Gadget)" "'claude_config': '$T/fresh-cfg'"
assert_contains "... a tool has a branch per task" "$(toml Gadget)" "'worktrees': True"
assert_contains "... and the chat sees it at once" "$(call list_spaces)" '"Gadget"'
cp "$T/spaces.toml" "$T/spaces.before"

desktop_as "$ME"
out="$(call create_space '{"kind":"idea","name":"Musings","area":"Notes"}')"
assert_contains "create_space: an idea in this account's area" "$out" "OK"
if [ -d "$T/notes/Musings/.beads" ]; then ok "... in the area's folder"; else bad "not in the area"; fi
unchanged "... which writes nothing to spaces.toml"
out="$(call create_space '{"kind":"idea","name":"Sketch"}')"
assert_contains "create_space: an idea goes in the account's one area without asking" "$out" "$T/notes/Sketch"
out="$(call create_space '{"kind":"idea","name":"Theirs","area":"Work notes"}')"
assert_contains "create_space: another account's area is refused" "$out" "ERR"
assert_contains "... naming this account's" "$out" "Notes"
if [ -e "$T/worknotes/Theirs" ]; then bad "made a folder in another account's area"; else ok "... and nothing made there"; fi
out="$(call create_space '{"kind":"tool","name":"Plain"}')"
assert_contains "create_space: on the default account" "$out" "OK"
assert_contains "... in spaces.toml" "$(toml Plain)" "'name': 'Plain'"
assert_not_contains "... with no claude_config" "$(toml Plain)" "claude_config"
cp "$T/spaces.toml" "$T/spaces.before"

assert_contains "a name with a / is refused" "$(call create_space '{"kind":"tool","name":"../escape"}')" "ERR"
assert_contains "a name starting with . is refused" "$(call create_space '{"kind":"tool","name":".hidden"}')" "ERR"
assert_contains "a name a space has is refused" "$(call create_space '{"kind":"tool","name":"acme"}')" "ERR"
assert_contains "a kind it doesn't know is refused" "$(call create_space '{"kind":"app","name":"Thing"}')" "ERR"
out="$(FAKE_INIT_RC=3 call create_space '{"kind":"tool","name":"Broken"}')"
assert_contains "a failed run is refused" "$out" "ERR"
assert_contains "... naming what it left" "$out" "Broken"
desktop_as "$FRESH"   # its account is an explicit claude_config, so it holds with HOME moved
out="$(HOME="$T" FAKE_INIT_RC=3 call create_space '{"kind":"tool","name":"Homed"}')"
assert_not_contains "... with the home folder as ~, never its path" "$out" "$T/"
assert_contains "... which is shown as ~" "$out" "~/dev/Homed"
rm -rf "$T/dev/Homed"; desktop_as "$ME"
assert_not_contains "... never offering a removal command to the chat" "$out" "rm -rf"
unchanged "... and spaces.toml is as it was"
assert_contains "a path is not an argument" "$(call create_space '{"kind":"tool","name":"Thing","root":"'$T'/x"}')" "ERR"
rm -rf "$T/dev/Broken"
if [ -e "$T/dev/Thing" ] || [ -e "$T/x" ]; then bad "a refused call made a folder"; else ok "... none of them made a folder"; fi
unchanged "... nor touched spaces.toml"

desktop_as 99999999-cccc-4ccc-8ccc-000000000009
out="$(call create_space '{"kind":"tool","name":"Orphan"}')"
assert_contains "no claude_config is on Desktop's account: refused" "$out" "ERR"
assert_contains "... saying how to fix it" "$out" "claude_config"
mkdir -p "$T/twin-cfg" "$T/twin"; printf '{"oauthAccount":{"accountUuid":"%s"}}' "$WORK" > "$T/twin-cfg/.claude.json"
cat >> "$T/spaces.toml" <<EOF
[[space]]
name = "twin"
root = "$T/twin"
claude_config = "$T/twin-cfg"
EOF
cp "$T/spaces.toml" "$T/spaces.before"
desktop_as "$WORK"
out="$(call create_space '{"kind":"tool","name":"Which"}')"
assert_contains "two claude_configs on Desktop's account: refused, it can't tell which" "$out" "ERR"
assert_contains "... saying to use the terminal" "$out" "wb-new-space"
rm "$T/desktop/config.json"
assert_contains "Desktop's account unknown: refused" "$(call create_space '{"kind":"tool","name":"Which"}')" "ERR"
if [ -e "$T/dev/Orphan" ] || [ -e "$T/dev/Which" ]; then bad "a refused call made a folder"; else ok "... no folders made"; fi
unchanged "... nor spaces.toml touched"
desktop_as "$ME"
unset WB_BD

# --- a store above the space's root (a space in a subfolder of the repo holding .beads) ---
NEST=44444444-eeee-4eee-8eee-000000000004
mkdir -p "$T/nest-cfg" "$T/mono/.git" "$T/mono/app" "$T/loose/repo/.git" "$T/loose/repo/sub"
printf '{"oauthAccount":{"accountUuid":"%s"}}' "$NEST" > "$T/nest-cfg/.claude.json"
mkstore "$T/mono" "$T/loose"
printf '[{"id":"mono-1","title":"Monorepo task","status":"open","priority":2,"issue_type":"task","labels":[]}]' > "$T/mono/.beads/fake.json"
printf '[{"id":"loose-1","title":"Not ours","status":"open","priority":2,"issue_type":"task","labels":[]}]' > "$T/loose/.beads/fake.json"
cp "$T/spaces.toml" "$T/spaces.nest-before"
cat >> "$T/spaces.toml" <<EOF
[[space]]
name = "nested"
root = "$T/mono/app"
beads = true
claude_config = "$T/nest-cfg"
[[space]]
name = "abovegit"
root = "$T/loose/repo/sub"
claude_config = "$T/nest-cfg"
EOF
desktop_as "$NEST"
out="$(call list_spaces)"
assert_contains "a store at the repo top, above the space's root: the space is seen" "$out" '"nested"'
assert_not_contains "... but not a store above the space's repo (someone else's)" "$out" '"abovegit"'
assert_contains "... and its tools work: list_beads" "$(call list_beads '{"space":"nested"}')" '"mono-1"'
assert_contains "... show_bead" "$(call show_bead '{"space":"nested","id":"mono-1"}')" "Monorepo task"
call update_bead '{"space":"nested","id":"mono-1","priority":1}' >/dev/null
assert_eq "... update_bead writes to that store" \
  "$(python3 -c "import json; print(json.load(open('$T/mono/.beads/fake.json'))[0]['priority'])")" "1"
out="$("$MCP" check 2>&1)"
assert_contains "check: lists the space on Desktop's account" "$out" "  nested"
assert_not_contains "... not the one with no store of its own" "$out" "abovegit"
cp "$T/spaces.nest-before" "$T/spaces.toml"; desktop_as "$ME"

# --- connect / check / disconnect ---
CFG="$T/desktop/claude_desktop_config.json"
printf '{"preferences":{"sidebarMode":"chat"},"mcpServers":{"other":{"command":"x"}}}' > "$CFG"
export WB_PGREP=false   # Desktop not running
out="$("$MCP" connect 2>&1)"; rc=$?
assert_eq "connect exits 0" "$rc" "0"
assert_contains "connect says to open Desktop" "$out" "Claude"
assert_eq "connect: Desktop's own settings and servers kept" \
  "$(python3 -c "import json; d=json.load(open('$CFG')); print(d['preferences'], sorted(d['mcpServers']))")" \
  "{'sidebarMode': 'chat'} ['other', 'workbench']"
assert_eq "connect: an absolute python 3.11+ runs wb-mcp serve" \
  "$(python3 -c "import json,os; w=json.load(open('$CFG'))['mcpServers']['workbench']; print(os.path.isabs(w['command']), w['args'][0].endswith('/bin/wb-mcp'), w['args'][1])")" \
  "True True serve"
assert_contains "connect: PATH finds bd" "$(python3 -c "import json; print(json.load(open('$CFG'))['mcpServers']['workbench']['env']['PATH'])")" "$REPO/tests/fake"
assert_eq "connect: WORKBENCH_CONFIG carried over when set" \
  "$(python3 -c "import json; print(json.load(open('$CFG'))['mcpServers']['workbench']['env']['WORKBENCH_CONFIG'])")" "$T/spaces.toml"
if [ -f "$CFG.wb-backup" ]; then ok "connect: backup made"; else bad "no backup"; fi
assert_contains "connect again: already" "$("$MCP" connect 2>&1)" "already"
printf '{"mcpServers":{}}' > "$CFG"
out="$(WB_PGREP=true "$MCP" connect 2>&1)"; rc=$?
assert_eq "connect while Desktop runs: refused" "$rc" "1"
assert_contains "... saying to quit it" "$out" "Quit"
assert_eq "... unchanged" "$(cat "$CFG")" '{"mcpServers":{}}'
assert_contains "disconnect while Desktop runs: refused too" "$("$MCP" connect >/dev/null; WB_PGREP=true "$MCP" disconnect 2>&1)" "Quit"
printf '{not json' > "$T/bad.json"; cp "$T/bad.json" "$CFG"
"$MCP" connect >/dev/null 2>&1; rc=$?
assert_eq "connect: unreadable config refused" "$rc" "1"
assert_eq "... left as it was" "$(cat "$CFG")" "{not json"
rm "$CFG" "$CFG.wb-backup"
"$MCP" connect >/dev/null 2>&1
assert_eq "connect: no config yet makes one" "$(python3 -c "import json; print(list(json.load(open('$CFG'))['mcpServers']))")" "['workbench']"
out="$("$MCP" check 2>&1)"
assert_contains "check: the spaces Desktop would see" "$out" "acme"
assert_not_contains "check: not another account's" "$out" "  work"
assert_contains "check: connected" "$out" "connected"
"$MCP" disconnect >/dev/null 2>&1
assert_eq "disconnect removes only workbench" "$(python3 -c "import json; print(json.load(open('$CFG')).get('mcpServers'))")" "{}"
finish
