#!/usr/bin/env bash
# wb-open <bead-id> (wb-alz.2): a new Terminal tab already in a session on that bead.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
unset FAKE_BD_DIR WORKBENCH_DRY_RUN   # fake bd reads each store's .beads/fake.json
export WORKBENCH_CONFIG="$T/spaces.toml" WB_OPEN_DIR="$T/open" TERM_PROGRAM=Apple_Terminal
export WB_OSASCRIPT="$REPO/tests/fake/fake-osascript" FAKE_OSA_ARGV_LOG="$T/osa.log" FAKE_OSA_OUT="tab /dev/ttys901"
export WB_OPEN_WAIT=1.5   # how long wb-open waits for its tab to take the bead
mkstore "$T/acme"; cp "$REPO/tests/fixtures/waves.json" "$T/acme/.beads/fake.json"
printf '[[space]]\nname = "Acme"\nroot = "%s"\nbeads = true\n' "$T/acme" > "$WORKBENCH_CONFIG"
O="$REPO/bin/wb-open"
queued() { ls "$T/open/queue" 2>/dev/null | wc -l | tr -d ' '; }
calls() { [ -f "$T/osa.log" ] && wc -l < "$T/osa.log" | tr -d ' ' || echo 0; }

# osascript that "opens" a tab on tty $1: a tab whose first prompt claims, as the launcher does
mktab() {  # NAME TTY [CMDS BEFORE THE CLAIM]
  printf '#!/usr/bin/env bash\n%s\n( sleep 0.4; "%s" claim %s > "%s/claimed-%s" ) >/dev/null 2>&1 &\necho "tab %s"\n' \
    "${3:-}" "$O" "$2" "$T" "$(basename "$2")" "$2" > "$T/$1"; chmod +x "$T/$1"; }
mktab osa-tab /dev/ttys901

out="$(WB_OSASCRIPT="$T/osa-tab" "$O" acme-a2 2>&1)"; rc=$?
assert_eq "an open bead: exit 0" "$rc" "0"
assert_contains "... says what it did" "$out" "opened a new Terminal tab on acme-a2"
assert_eq "... its tab took the bead" "$(cat "$T/claimed-ttys901")" "acme-a2"
assert_eq "... and nothing is left queued" "$(queued)" "0"
"$O" acme-a2 >/dev/null 2>&1   # the real script's way of asking, logged
assert_contains "it asks for a tab: Cmd-T through System Events" "$(cat "$T/osa.log")" 'keystroke \"t\" using command down'
assert_contains "... and for the new tab's tty" "$(cat "$T/osa.log")" 'tty of selected tab of front window'

# a tab that never takes it: wb-open takes it back and says so, rather than claiming success
rm -rf "$T/open"
out="$("$O" acme-a2 2>&1)"; rc=$?
assert_eq "the tab never took it: exits 1" "$rc" "1"
assert_contains "... says so and how to start it" "$out" "in it, run: launch acme-a2"
assert_eq "... and takes the bead back" "$(queued)" "0"
# Terminal didn't say which tab: nothing queued, no success
out="$(FAKE_OSA_OUT=tab "$O" acme-a2 2>&1)"; rc=$?
assert_eq "no tty from Terminal: exits 1" "$rc" "1"
assert_contains "... says to launch by hand" "$out" "in a new tab, run: launch acme-a2"
assert_eq "... and leaves nothing queued" "$(queued)" "0"

# claim: only the tab the ticket is addressed to takes it
mkdir -p "$T/open/queue"
echo '{"bead": "acme-a2", "tty": "/dev/ttys901"}' > "$T/open/queue/1-ttys901.json"
"$O" claim /dev/ttys902 >/dev/null 2>&1; rc=$?
assert_eq "a tab opened meanwhile (another tty) takes nothing" "$rc" "1"
assert_eq "... and leaves the other tab's bead queued" "$(queued)" "1"
assert_eq "the tab it's addressed to takes it" "$("$O" claim /dev/ttys901)" "acme-a2"
"$O" claim /dev/ttys901 >/dev/null 2>&1; rc=$?
assert_eq "... once" "$rc" "1"
echo '{"bead": "acme-a1", "tty": "/dev/ttys901"}' > "$T/open/queue/1-ttys901.json"
touch -t 202001010000 "$T/open/queue/1-ttys901.json"
"$O" claim /dev/ttys901 >/dev/null 2>&1; rc=$?
assert_eq "a ticket whose tab never came isn't taken by a later tab on a reused tty" "$rc" "1"
assert_eq "... and is cleared" "$(queued)" "0"
echo '{"bead": "acme-a1"}' > "$T/open/queue/1-acme-a1.json"
"$O" claim /dev/ttys901 >/dev/null 2>&1; rc=$?
assert_eq "an unaddressed ticket is taken by no tab" "$rc" "1"
rm -f "$T/open/queue/"*
assert_eq "claim needs a tty" "$("$O" claim >/dev/null 2>&1; echo $?)" "2"

# a ticket still pending (Terminal hasn't answered yet): a new tab waits briefly for it
echo '{"bead": "acme-a2"}' > "$T/open/queue/5.pending"
( sleep 0.5; echo '{"bead": "acme-a2", "tty": "/dev/ttys903"}' > "$T/open/queue/5-ttys903.json"; rm "$T/open/queue/5.pending" ) &
assert_eq "a pending ticket addressed to this tab while it waits is taken" "$("$O" claim /dev/ttys903)" "acme-a2"
wait
echo '{"bead": "acme-a2"}' > "$T/open/queue/6.pending"
start=$(date +%s); "$O" claim /dev/ttys904 >/dev/null 2>&1; rc=$?; took=$(( $(date +%s) - start ))
assert_eq "a pending ticket that stays pending (a permission dialog): the tab gives up" "$rc" "1"
[ "$took" -le 5 ] && ok "... after a few seconds ($took s)" || bad "... after a few seconds" "$took s"
assert_eq "... and leaves it for its own tab" "$(queued)" "1"
touch -t 202001010000 "$T/open/queue/6.pending"
"$O" claim /dev/ttys904 >/dev/null 2>&1
assert_eq "a pending ticket whose wb-open died is cleared" "$(queued)" "0"

# a tab the user opens during a slow permission dialog neither takes the bead nor expires it
mktab osa-slow /dev/ttys905 "\"$O\" claim /dev/ttys906 > \"$T/claimed-meanwhile\"; touch -t 202001010000 \"$T\"/open/queue/*.pending"
out="$(WB_OSASCRIPT="$T/osa-slow" "$O" acme-a2 2>&1)"; rc=$?
assert_eq "a tab opened meanwhile: exit 0" "$rc" "0"
assert_eq "... the tab opened meanwhile got nothing" "$(cat "$T/claimed-meanwhile")" ""
assert_eq "... wb-open's own tab took the bead" "$(cat "$T/claimed-ttys905")" "acme-a2"

# refusals: in the asking session, before any tab opens, leaving nothing queued
rm -f "$T/osa.log"
refuses() {  # NAME EXPECTED-TEXT CMD…
  local name=$1 want=$2; shift 2
  local out rc; out="$("$@" 2>&1)"; rc=$?
  [ "$rc" != 0 ] && ok "$name: exits non-zero" || bad "$name: exits non-zero" "$out"
  assert_contains "$name: says why" "$out" "$want"
  assert_eq "$name: no tab asked for" "$(calls)" "0"
  assert_eq "$name: nothing queued" "$(queued)" "0"
}
refuses "a closed bead" "acme-z1 is closed" "$O" acme-z1
refuses "an unknown bead" "no space has a bead nope-9" "$O" nope-9
refuses "a short id" "not a full bead id" "$O" a2
refuses "not Apple Terminal" "only Apple Terminal" env TERM_PROGRAM=iTerm.app "$O" acme-a2
refuses "no TERM_PROGRAM" "only Apple Terminal" env -u TERM_PROGRAM "$O" acme-a2
refuses "no osascript" "osascript" env WB_OSASCRIPT="$T/none" "$O" acme-a2
refuses "auto-start off: no tab would take it" "WORKBENCH_NO_LAUNCH" env WORKBENCH_NO_LAUNCH=1 "$O" acme-a2
out="$("$O" 2>&1)"; rc=$?
assert_eq "no bead id: usage, exit 2" "$rc" "2"

# Terminal's answers: each refusal says how to fix it and takes the ticket back
export FAKE_OSA_RC=1
out="$(FAKE_OSA_ERR='execution error: System Events got an error: osascript is not allowed to send keystrokes. (1002)' "$O" acme-a2 2>&1)"; rc=$?
assert_eq "no Accessibility: exits 1" "$rc" "1"
assert_contains "... says where to grant it" "$out" "Privacy & Security > Accessibility"
assert_eq "... and leaves nothing queued" "$(queued)" "0"
out="$(FAKE_OSA_ERR='execution error: Not authorized to send Apple events to System Events. (-1743)' "$O" acme-a2 2>&1)"
assert_contains "no Automation: says where to grant it" "$out" "Privacy & Security > Automation"
assert_eq "... and leaves nothing queued" "$(queued)" "0"
out="$(FAKE_OSA_ERR='boom' "$O" acme-a2 2>&1)"
assert_contains "another failure: shows osascript's words" "$out" "boom"
assert_eq "... and leaves nothing queued" "$(queued)" "0"
unset FAKE_OSA_RC
# no Terminal window to add a tab to: it opens a window, and says so
mktab osa-window /dev/ttys907; sed -i '' 's/echo "tab /echo "window /' "$T/osa-window"
out="$(WB_OSASCRIPT="$T/osa-window" "$O" acme-a2 2>&1)"
assert_contains "no window open: says it opened a window" "$out" "no Terminal window was open"
rm -rf "$T/open"

# WORKBENCH_DRY_RUN: checks the bead, then prints instead of queueing or opening
rm -f "$T/osa.log"
out="$(WORKBENCH_DRY_RUN=1 "$O" acme-a2 2>&1)"
assert_contains "dry run prints" "$out" "DRY-RUN: would open a new Terminal tab on acme-a2"
assert_eq "dry run opens nothing" "$(calls)" "0"
assert_eq "dry run queues nothing" "$(queued)" "0"

finish
