#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
T="$(cd "$T" && pwd -P)"
S="$REPO/bin/wb-ship"
unset WB_SHIP_TTY FAKE_GH_PRS FAKE_GH_REPO FAKE_GH_CHECKS_FILE FAKE_GH_MERGE_RC FAKE_GH_HEAD_FILE
export WORKBENCH_CONFIG="$T/spaces.toml" WB_SHIP_INTERVAL=0 WB_SHIP_GRACE=0 FAKE_GH_LOG="$T/gh.log"
conf() { printf '[[space]]\nname = "Acme"\nroot = "%s"\nworktrees = true\nspace_key = "acme"\n%s\n' "$1" "${2:-}" > "$WORKBENCH_CONFIG"; }
wt() { local p="$1-wt-$(printf '%s' "$2" | tr / -)"; git -C "$1" worktree add -q -b "$2" "$p" main; printf '%s\n' "$p"; }
commit() { echo "$2" > "$1/$2.txt"; git -C "$1" add "$2.txt"; git -C "$1" commit -q -m "add $2"; }
checks() { printf '%s\n' "$@" > "$T/checks"; export FAKE_GH_CHECKS_FILE="$T/checks"; }
heads() { printf '%s\n' "$@" > "$T/heads"; export FAKE_GH_HEAD_FILE="$T/heads"; }
GREEN_JSON='[{"name":"tests","bucket":"pass","link":"https://ci/1"}]'
log() { cat "$T/gh.log" 2>/dev/null; }
fresh() { rm -f "$T/gh.log"; }

h="$T/r"; setup_repo "$h"; mkstore "$h"; conf "$h"

# ---- refusals
w=$(wt "$h" feat/dirty); echo x > "$w/x.txt"
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "dirty: refused" "$rc" "1"; assert_contains "dirty: says so" "$out" "uncommitted changes"
out=$("$S" "$h" 2>&1); rc=$?
assert_eq "on the default branch: refused" "$rc" "1"; assert_contains "and says so" "$out" "on main"

fresh; w=$(wt "$h" feat/empty)
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "nothing beyond main: exits 0" "$rc" "0"; assert_contains "says nothing to ship" "$out" "nothing to ship"
assert_not_contains "and opens no pull request" "$(log)" "pr create"

# ---- green: reported, never merged; merging is the repo's and GitHub's
fresh; checks "$GREEN_JSON"
w=$(wt "$h" feat/green); commit "$w" g; sha=$(git -C "$w" rev-parse HEAD)
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "green: exits 0" "$rc" "0"
assert_eq "pushed the branch" "$(git -C "$h" ls-remote origin refs/heads/feat/green | cut -f1)" "$sha"
assert_contains "opened the pull request against main from the branch" "$(log)" "pr create --base main --head feat/green --fill"
assert_contains "names it" "$out" "PR #7"
assert_contains "says merging is GitHub's" "$out" "merging is GitHub's"
assert_contains "... with where to merge it" "$out" "https://github.com/acme/app/pull/7"
assert_not_contains "merged nothing" "$(log)" "pr merge"
assert_not_contains "prints no yes to run" "$out" "--yes="
assert_contains "says the worktree goes once it's merged" "$out" "Once it's merged, when you /exit"

# ---- the report: the repo's own labels, review decision and auto-merge, read from GitHub
fresh; checks "$GREEN_JSON"
out=$(FAKE_GH_VIEW='{"state":"OPEN","labels":[{"name":"tier:A"},{"name":"docs"}],"reviewDecision":"REVIEW_REQUIRED","autoMergeRequest":{"mergeMethod":"SQUASH"},"url":"https://github.com/acme/app/pull/7"}' "$S" "$w" 2>&1); rc=$?
assert_eq "report: exits 0" "$rc" "0"
assert_contains "report: the repo's labels, as they are" "$out" "labels: tier:A, docs"
assert_contains "report: the review decision" "$out" "REVIEW_REQUIRED"
assert_contains "report: auto-merge is on" "$out" "auto-merge: on"
fresh; checks "$GREEN_JSON"
out=$(FAKE_BD_LOG="$T/bd.log" FAKE_GH_VIEW='{"state":"MERGED","mergedBy":{"login":"app/github-actions"},"labels":[],"url":"u"}' "$S" "$w" 2>&1); rc=$?
assert_eq "merged by the repo's own workflow while it waited: exits 0" "$rc" "0"
assert_contains "... and says who merged it" "$out" "merged into main by app/github-actions"
assert_not_contains "... merging nothing itself" "$(log)" "pr merge"

# ---- the old merge flags are gone, and say so
for f in --yes="${sha:0:12}" --ask --method=squash; do
  fresh; out=$("$S" "$f" "$w" 2>&1); rc=$?
  assert_eq "$f: usage" "$rc" "2"
  assert_contains "$f: says wb-ship doesn't merge" "$out" "never merges"
  assert_not_contains "$f: merged nothing" "$(log)" "pr merge"
done

# ---- red
fresh; checks '[{"name":"tests","bucket":"fail","link":"https://ci/2"},{"name":"lint","bucket":"pass","link":""}]'
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "red: exits 1" "$rc" "1"; assert_contains "names the failing check" "$out" "tests"
fresh; checks '[{"name":"tests","bucket":"cancel","link":""}]'
"$S" "$w" >/dev/null 2>&1; assert_eq "cancelled counts as red" "$?" "1"

# ---- waiting
fresh; checks '[{"name":"tests","bucket":"pending","link":""}]' "$GREEN_JSON"
out=$("$S" "$w" 2>&1); assert_eq "pending, then green: exits 0" "$?" "0"; assert_contains "... all passed" "$out" "all checks passed"
fresh; checks '[{"name":"tests","bucket":"pending","link":""}]'
out=$("$S" --wait=0 "$w" 2>&1); rc=$?
assert_eq "still pending at the deadline: exits 11" "$rc" "11"; assert_contains "and says to run it again" "$out" "run wb-ship again"
fresh; checks none "$GREEN_JSON"
out=$(WB_SHIP_GRACE=60 "$S" "$w" 2>&1)
assert_eq "no checks yet, inside the grace period: waits for them" "$?" "0"
assert_contains "and reports them once they passed" "$out" "all checks passed"
fresh; checks none
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "no checks after the grace period: reported, exits 0" "$rc" "0"
assert_contains "says no CI ran" "$out" "no CI checks"
fresh; checks '[{"name":"docs","bucket":"skipping","link":""}]'
out=$("$S" "$w" 2>&1); assert_contains "skipped checks count as passing" "$out" "all checks passed"

# ---- checks only count for the pushed commit: right after a push GitHub can still show the
# PR's previous head, whose green run isn't this commit's
old=0123456789abcdef0123456789abcdef01234567
fresh; checks "$GREEN_JSON"; heads "$old"
out=$("$S" --wait=0 "$w" 2>&1); rc=$?
assert_eq "GitHub still on the previous head, its checks green: not green, exits 11" "$rc" "11"
assert_not_contains "never says all checks passed" "$out" "all checks passed"
assert_contains "says GitHub hasn't the pushed commit yet" "$out" "GitHub hasn't shown ${sha:0:12}"
fresh; checks none; heads "$old"
out=$("$S" --wait=0 "$w" 2>&1); rc=$?
assert_eq "previous head and no checks, past the grace period: still waiting, exits 11" "$rc" "11"
assert_not_contains "not called no CI" "$out" "no CI checks"
fresh; checks "$GREEN_JSON"; heads "$old" "$old" "$sha"
out=$("$S" "$w" 2>&1)
assert_eq "previous head, then the pushed one with green checks: exits 0" "$?" "0"
assert_contains "... green" "$out" "all checks passed"
fresh; checks none "$GREEN_JSON"; heads "$old" "$old" "$sha"
out=$(WB_SHIP_INTERVAL=1 WB_SHIP_GRACE=1 "$S" "$w" 2>&1)
assert_contains "the grace period starts once GitHub has the pushed head" "$out" "all checks passed"
assert_not_contains "... so a slow head isn't called no CI" "$out" "no CI checks"
fresh; checks "$GREEN_JSON"; heads fail
out=$("$S" --wait=0 "$w" 2>&1); rc=$?
assert_eq "GitHub's head unreadable: not green, exits 11" "$rc" "11"
assert_not_contains "and not called passed" "$out" "all checks passed"
unset FAKE_GH_HEAD_FILE

# ---- existing pull requests
fresh; checks "$GREEN_JSON"
export FAKE_GH_PRS='[{"number":9,"state":"OPEN","headRefOid":"x","url":"https://github.com/acme/app/pull/9"}]'
out=$("$S" "$w" 2>&1)
assert_not_contains "an open pull request is reused" "$(log)" "pr create"; assert_contains "and named" "$out" "PR #9"
fresh; export FAKE_GH_PRS="[{\"number\":5,\"state\":\"MERGED\",\"headRefOid\":\"$sha\",\"url\":\"u\",\"mergedBy\":{\"login\":\"owner\"}}]"
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "already merged at this HEAD: exits 0" "$rc" "0"; assert_contains "says so" "$out" "already merged by PR #5"
assert_not_contains "and opens nothing" "$(log)" "pr create"
fresh; export FAKE_GH_PRS='[{"number":4,"state":"MERGED","headRefOid":"old","url":"u"},{"number":3,"state":"CLOSED","headRefOid":"x","url":"u"}]'
checks "$GREEN_JSON"; "$S" "$w" >/dev/null 2>&1
assert_contains "a merged PR behind HEAD or a closed one: a new pull request" "$(log)" "pr create"
unset FAKE_GH_PRS

# ---- its bead hears about it: the pull request when it opens, the merge once GitHub has it (once)
fresh; checks "$GREEN_JSON"
w=$(wt "$h" feat/noted); commit "$w" n; nsha=$(git -C "$w" rev-parse HEAD)
printf '[{"id":"acme-1","title":"Noted","status":"in_progress","notes":"Branch: feat/noted (worktree at %s)"}]\n' "$w" > "$h/.beads/fake.json"
rm -f "$T/bd.log"; FAKE_BD_LOG="$T/bd.log" "$S" "$w" >/dev/null 2>&1
assert_contains "bead: the pull request is noted" "$(cat "$T/bd.log")" "update acme-1 --append-notes PR #7 opened: https://github.com/acme/app/pull/7"
assert_not_contains "bead: no merge noted while it's open" "$(cat "$T/bd.log")" "merged"
rm -f "$T/bd.log"; fresh
export FAKE_GH_PRS="[{\"number\":7,\"state\":\"MERGED\",\"headRefOid\":\"$nsha\",\"url\":\"u\",\"mergedBy\":{\"login\":\"app/github-actions\"}}]"
FAKE_BD_LOG="$T/bd.log" "$S" "$w" >/dev/null 2>&1
assert_contains "bead: the merge is noted, with who merged it" "$(cat "$T/bd.log")" "update acme-1 --append-notes PR #7 merged into main by app/github-actions"
printf '[{"id":"acme-1","title":"Noted","status":"in_progress","notes":"Branch: feat/noted (worktree at %s)\\nPR #7 merged into main by app/github-actions."}]\n' "$w" > "$h/.beads/fake.json"
rm -f "$T/bd.log"; FAKE_BD_LOG="$T/bd.log" "$S" "$w" >/dev/null 2>&1
assert_not_contains "bead: the merge isn't noted twice" "$(cat "$T/bd.log")" "--append-notes"
unset FAKE_GH_PRS

# ---- the bead closes once the pull request merges, not before: closed while it's open, the
# work looks shipped when it may never merge
w=$(wt "$h" feat/order); commit "$w" o; osha=$(git -C "$w" rev-parse HEAD)
printf '[{"id":"acme-3","title":"Order","status":"in_progress","notes":"Branch: feat/order (worktree at %s)"}]\n' "$w" > "$h/.beads/fake.json"
fresh; checks "$GREEN_JSON"; out=$("$S" "$w" 2>&1)
assert_contains "open: the bead stays in progress until it merges" "$out" "Leave acme-3 in progress until PR #7 merges"
assert_not_contains "open: no close yet" "$out" "bd close"
assert_not_contains "open, bead in progress: no warning" "$out" "already closed"
out=$(FAKE_GH_VIEW='{"state":"MERGED","mergedBy":{"login":"owner"},"labels":[],"url":"u"}' "$S" "$w" 2>&1)
assert_contains "merged while it waited: close the bead now" "$out" "close acme-3 now: bd close acme-3 --reason="
fresh; out=$(FAKE_GH_PRS="[{\"number\":7,\"state\":\"MERGED\",\"headRefOid\":\"$osha\",\"url\":\"u\"}]" "$S" "$w" 2>&1)
assert_contains "already merged: close the bead now" "$out" "close acme-3 now: bd close acme-3 --reason="
printf '[{"id":"acme-3","title":"Order","status":"closed","notes":"Branch: feat/order (worktree at %s)"}]\n' "$w" > "$h/.beads/fake.json"
fresh; out=$("$S" "$w" 2>&1)
assert_contains "closed while its PR is open: says so, with the fix" "$out" "acme-3 is already closed, but PR #7 isn't merged: bd reopen acme-3"
out=$(FAKE_GH_VIEW='{"state":"MERGED","mergedBy":{"login":"owner"},"labels":[],"url":"u"}' "$S" "$w" 2>&1)
assert_not_contains "closed and merged: nothing to do for the bead" "$out" "bd close acme-3"
assert_not_contains "closed and merged: no warning" "$out" "already closed"
checks '[{"name":"tests","bucket":"fail","link":"l"}]'; fresh; out=$("$S" "$w" 2>&1)
assert_contains "closed while its PR is red: says so too" "$out" "acme-3 is already closed, but PR #7 isn't merged"

# ---- a space with its own close command (close_cmd): that, filled in, instead of bd close (wb-rvq)
conf "$h" 'close_cmd = '"'"'scripts/finish {id} --pr {pr} --reason "<what shipped; what did not>" --apply'"'"
printf '[{"id":"acme-3","title":"Order","status":"in_progress","notes":"Branch: feat/order (worktree at %s)"}]\n' "$w" > "$h/.beads/fake.json"
checks "$GREEN_JSON"; fresh
out=$(FAKE_GH_VIEW='{"state":"MERGED","mergedBy":{"login":"owner"},"labels":[],"url":"u"}' "$S" "$w" 2>&1)
assert_contains "close_cmd, merged while it waited: the space's command with the id and PR filled in" "$out" \
  "close acme-3 now, from $w: scripts/finish acme-3 --pr 7 --reason \"<what shipped; what did not>\" --apply"
assert_not_contains "close_cmd: no bare bd close" "$out" "bd close"
fresh; out=$(FAKE_GH_PRS="[{\"number\":9,\"state\":\"MERGED\",\"headRefOid\":\"$osha\",\"url\":\"u\"}]" "$S" "$w" 2>&1)
assert_contains "close_cmd, already merged: filled in with that PR" "$out" "scripts/finish acme-3 --pr 9 --reason"
out=$("$S" "$w" 2>&1)
assert_contains "close_cmd, still open: no close yet" "$out" "Leave acme-3 in progress until PR #7 merges"
assert_not_contains "close_cmd, still open: no command yet" "$out" "scripts/finish"
conf "$h"
# the space's root is a folder inside the repo: the command runs from that folder in the worktree
h2="$T/mono"; setup_repo "$h2"; mkdir -p "$h2/app"; : > "$h2/app/keep"; git -C "$h2" add app/keep; git -C "$h2" commit -q -m app
git -C "$h2" push -q origin main; mkstore "$h2/app"
printf '[[space]]\nname = "Acme"\nroot = "%s"\nworktrees = true\nspace_key = "acme"\nclose_cmd = "scripts/finish {id} --pr {pr}"\n' "$h2/app" > "$WORKBENCH_CONFIG"
w2=$(wt "$h2" feat/sub); commit "$w2" s
printf '[{"id":"acme-4","title":"Sub","status":"in_progress","notes":"Branch: feat/sub (worktree at %s)"}]\n' "$w2" > "$h2/app/.beads/fake.json"
fresh; out=$(FAKE_GH_VIEW='{"state":"MERGED","mergedBy":{"login":"owner"},"labels":[],"url":"u"}' "$S" "$w2" 2>&1)
assert_contains "close_cmd, root in a subfolder: run from that folder of the worktree" "$out" \
  "close acme-4 now, from $w2/app: scripts/finish acme-4 --pr 7"
conf "$h"
printf '[]\n' > "$h/.beads/fake.json"

# ---- the space's GitHub account, as new-session uses it
conf "$h" 'gh_account = "acme-bot"'
fresh; checks "$GREEN_JSON"; FAKE_GH_ACTIVE=someone "$S" "$w" >/dev/null 2>&1
assert_contains "switches gh to the space's account first" "$(head -3 "$T/gh.log")" "auth switch --user acme-bot"
conf "$h"

# ---- the space's before_end is end-session's: wb-ship merges nothing, so it doesn't run it
export MARKERS="$T/markers"; mkdir -p "$MARKERS"
conf "$h" "before_end = 'echo ran > \"\$MARKERS/env\"; exit 1'"
fresh; checks "$GREEN_JSON"
w=$(wt "$h" feat/gated); commit "$w" gt
out=$("$S" "$w" 2>&1); assert_eq "before_end set: green still exits 0" "$?" "0"
assert_contains "... but warns it isn't run before the merge" "$out" "before_end"
[ -e "$MARKERS/env" ] && bad "before_end not run by wb-ship" || ok "before_end not run by wb-ship"
conf "$h"

# ---- nothing to ship says how to end the session
out=$("$S" "$(wt "$h" feat/nothing)" 2>&1)
assert_contains "nothing to ship: the end-session line" "$out" "end-session"
w=$(wt "$h" feat/merged-commit)
printf '[{"id":"acme-2","title":"M","status":"in_progress","notes":"Branch: feat/merged-commit (worktree at %s)"}]\n' "$w" > "$h/.beads/fake.json"
rm -f "$T/bd.log"; FAKE_BD_LOG="$T/bd.log" FAKE_GH_PRS='[{"number":8,"state":"MERGED","headRefOid":"x","url":"u","mergedBy":{"login":"owner"}}]' "$S" "$w" >/dev/null 2>&1
assert_not_contains "nothing to ship: an old merged PR at another head isn't credited" "$(cat "$T/bd.log")" "merged"
msha=$(git -C "$w" rev-parse HEAD)
rm -f "$T/bd.log"; FAKE_BD_LOG="$T/bd.log" FAKE_GH_PRS="[{\"number\":8,\"state\":\"MERGED\",\"headRefOid\":\"$msha\",\"url\":\"u\",\"mergedBy\":{\"login\":\"owner\"}}]" "$S" "$w" >/dev/null 2>&1
assert_contains "merged by a merge commit (nothing to ship): the merge is noted" "$(cat "$T/bd.log")" "update acme-2 --append-notes PR #8 merged into main by owner"

# ---- a rejected push stops everything
fresh; w=$(wt "$h" feat/rejected); commit "$w" a; git -C "$w" push -q -u origin feat/rejected
git -C "$w" commit -q --amend -m "rewritten"
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "push rejected: exits 1" "$rc" "1"; assert_contains "says the push failed" "$out" "push"
assert_not_contains "no pull request" "$(log)" "pr create"

# ---- a branch that conflicts with main: said before the push, with the files and the fix (wb-ykl)
# GitHub runs no checks on a conflicting pull request and its auto-merge waits forever, silently.
fresh; checks "$GREEN_JSON"
w=$(wt "$h" feat/clash); echo mine > "$w/shared.txt"; git -C "$w" add shared.txt; git -C "$w" commit -q -m mine
echo theirs > "$h/shared.txt"; git -C "$h" add shared.txt; git -C "$h" commit -q -m theirs; git -C "$h" push -q origin main
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "conflicts with main: exits 12" "$rc" "12"
assert_contains "... says it conflicts with main" "$out" "conflicts with main"
assert_contains "... names the file" "$out" "shared.txt"
assert_contains "... and the fix: merge, never rebase" "$out" "git merge origin/main"
assert_eq "... and pushes nothing" "$(git -C "$h" ls-remote origin refs/heads/feat/clash)" ""
assert_not_contains "... nor opens a pull request" "$(log)" "pr create"
git -C "$w" merge -q -X ours --no-edit origin/main >/dev/null 2>&1
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "once main is merged in: ships again" "$rc" "0"

# ---- what GitHub says of mergeability, in the report (wb-ykl)
fresh; checks "$GREEN_JSON"; w=$(wt "$h" feat/dirty-remote); commit "$w" dr
out=$(FAKE_GH_VIEW='{"state":"OPEN","mergeable":"CONFLICTING","mergeStateStatus":"DIRTY","labels":[],"autoMergeRequest":{"mergeMethod":"MERGE"},"url":"u"}' "$S" "$w" 2>&1); rc=$?
assert_eq "GitHub says it conflicts (main moved meanwhile): exits 12" "$rc" "12"
assert_contains "... says so, with the fix" "$out" "conflicts with main"
assert_contains "... merge, not rebase" "$out" "git merge origin/main"
fresh; checks "$GREEN_JSON"
out=$(FAKE_GH_VIEW='{"state":"OPEN","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","labels":[],"autoMergeRequest":null,"url":"u"}' "$S" "$w" 2>&1); rc=$?
assert_eq "green, no auto-merge: exits 0" "$rc" "0"
assert_contains "... says nothing will merge it on its own" "$out" "auto-merge: off"
fresh; checks "$GREEN_JSON"
out=$(FAKE_GH_VIEW='{"state":"OPEN","mergeable":"MERGEABLE","mergeStateStatus":"BLOCKED","labels":[{"name":"hold"}],"autoMergeRequest":null,"url":"u"}' "$S" "$w" 2>&1)
assert_contains "blocked: says what GitHub says" "$out" "blocked"

# ---- no origin
n="$T/noorigin"; git init -q -b main "$n"; git -C "$n" config user.email t@example.com; git -C "$n" config user.name t
git -C "$n" commit -q --allow-empty -m init; git -C "$n" checkout -q -b feat/x; git -C "$n" commit -q --allow-empty -m x
out=$("$S" "$n" 2>&1); rc=$?
assert_eq "no origin: refused" "$rc" "1"; assert_contains "and says so" "$out" "no origin"
finish
