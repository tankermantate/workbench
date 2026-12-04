#!/usr/bin/env bash
# wb-open <bead-id> (wb-alz.2): a new Terminal tab already in a session on that bead.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
unset FAKE_BD_DIR WORKBENCH_DRY_RUN   # fake bd reads each store's .beads/fake.json
export WORKBENCH_CONFIG="$T/spaces.toml" WB_OPEN_DIR="$T/open" TERM_PROGRAM=Apple_Terminal
export WB_OSASCRIPT="$REPO/tests/fake/fake-osascript" FAKE_OSA_ARGV_LOG="$T/osa.log" FAKE_OSA_OUT=tab
mkstore "$T/acme"; cp "$REPO/tests/fixtures/waves.json" "$T/acme/.beads/fake.json"
printf '[[space]]\nname = "Acme"\nroot = "%s"\nbeads = true\n' "$T/acme" > "$WORKBENCH_CONFIG"
O="$REPO/bin/wb-open"
queued() { ls "$T/open/queue" 2>/dev/null | wc -l | tr -d ' '; }
calls() { [ -f "$T/osa.log" ] && wc -l < "$T/osa.log" | tr -d ' ' || echo 0; }

out="$("$O" acme-a2 2>&1)"; rc=$?
assert_eq "an open bead: exit 0" "$rc" "0"
assert_contains "... says what it's doing" "$out" "opening a new Terminal tab on acme-a2"
assert_eq "... queues one ticket" "$(queued)" "1"
assert_contains "... naming the bead" "$(cat "$T"/open/queue/*.json)" '"bead": "acme-a2"'
assert_eq "... and asks Terminal once" "$(calls)" "1"
assert_contains "... for a tab: Cmd-T through System Events" "$(cat "$T/osa.log")" 'keystroke \"t\" using command down'
assert_eq "a claimed bead opens too (launch resumes its worktree)" "$("$O" acme-c2 >/dev/null 2>&1; echo $?)" "0"

# claim: the new tab's launcher takes the oldest fresh ticket, once
assert_eq "claim prints the oldest bead" "$("$O" claim)" "acme-a2"
assert_eq "claim takes the next one" "$("$O" claim)" "acme-c2"
"$O" claim >/dev/null 2>&1; rc=$?
assert_eq "an empty queue: claim exits 1" "$rc" "1"
mkdir -p "$T/open/queue"; echo '{"bead": "acme-a1"}' > "$T/open/queue/1-acme-a1.json"
touch -t 202001010000 "$T/open/queue/1-acme-a1.json"
"$O" claim >/dev/null 2>&1; rc=$?
assert_eq "a ticket no tab took in time is never claimed" "$rc" "1"
assert_eq "... and is cleared" "$(queued)" "0"
# the claim window starts once the tab is asked for, not before a slow permission dialog
printf '#!/usr/bin/env bash\ntouch -t 202001010000 "%s"/open/queue/*.json   # the dialog outlasted the window\necho tab\n' "$T" > "$T/slow-osa"
chmod +x "$T/slow-osa"
WB_OSASCRIPT="$T/slow-osa" "$O" acme-a1 >/dev/null 2>&1
assert_eq "a slow permission dialog doesn't expire the bead" "$("$O" claim)" "acme-a1"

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
out="$(FAKE_OSA_OUT=window "$O" acme-a2 2>&1)"
assert_contains "no window open: says it opened a window" "$out" "no Terminal window was open"
rm -rf "$T/open"

# WORKBENCH_DRY_RUN: checks the bead, then prints instead of queueing or opening
rm -f "$T/osa.log"
out="$(WORKBENCH_DRY_RUN=1 "$O" acme-a2 2>&1)"
assert_contains "dry run prints" "$out" "DRY-RUN: would open a new Terminal tab on acme-a2"
assert_eq "dry run opens nothing" "$(calls)" "0"
assert_eq "dry run queues nothing" "$(queued)" "0"

finish
