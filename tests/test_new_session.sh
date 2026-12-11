#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
T="$(cd "$T" && pwd -P)"
unset CLAUDECODE FAKE_BD_DIR WORKBENCH_DRY_RUN
NS="$REPO/bin/new-session"
export WB_WORKTREES_DIR="$T/wts" WORKBENCH_CONFIG="$T/spaces.toml"
export FAKE_BD_LOG="$T/bd.log" FAKE_GH_LOG="$T/gh.log" HOOK_OUT="$T/hook.env" WB_STATE_DIR="$T/state"

# Acme: origin; project in app/; tracked bead store at the repo top.
A="$T/acme"; setup_repo "$A"
mkdir -p "$A/app"; mkstore "$A"; : > "$A/app/keep"
# a leftover .beads (no database) nearer the project than the real store
mkdir -p "$A/app/.beads"; : > "$A/app/.beads/issues.jsonl"
mkdir -p "$T/elsewhere"   # a live worktree some other session holds a bead in
cat > "$A/.beads/fake.json" <<EOF
[{"id":"acme-a1","title":"Fix the Login Page!","issue_type":"bug","status":"open"},
 {"id":"acme-a2","title":"Add CSV export","issue_type":"feature","status":"open"},
 {"id":"acme-a3","title":"Hook fails here","issue_type":"task","status":"open"},
 {"id":"acme-a4","title":"Home folder","issue_type":"task","status":"open"},
 {"id":"acme-a5","title":"Shadow store","issue_type":"task","status":"open"},
 {"id":"acme-a7","title":"Check skipped","issue_type":"task","status":"open"},
 {"id":"acme-b1","title":"Held elsewhere","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/elsewhere"}},
 {"id":"acme-b2","title":"Held by a gone worktree","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/gone"}},
 {"id":"acme-b3","title":"Held by a note","issue_type":"task","status":"in_progress","notes":"Branch: feat/x (worktree at $T/elsewhere)"},
 {"id":"acme-b4","title":"Named by a PR","issue_type":"task","status":"open"},
 {"id":"acme-b5","title":"Claimed by hand","issue_type":"task","status":"in_progress"},
 {"id":"acme-b6","title":"Space check","issue_type":"task","status":"open"},
 {"id":"acme-b8","title":"Gh down","issue_type":"task","status":"open"},
 {"id":"acme-b9","title":"No gh","issue_type":"task","status":"open"},
 {"id":"acme-b10","title":"Logged out","issue_type":"task","status":"open"},
 {"id":"acme-b11","title":"Resumed in its PR","issue_type":"task","status":"open"},
 {"id":"acme-b12","title":"Two PR worktrees","issue_type":"task","status":"open"},
 {"id":"acme-b13","title":"Mentioned by another PR","issue_type":"task","status":"open"},
 {"id":"acme-b14","title":"Its PR worktree is taken","issue_type":"task","status":"open"},
 {"id":"acme-b15","title":"Holds that worktree","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/pr-wt3"}},
 {"id":"acme-b16","title":"Opened again after a resume","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/pr-wt4"}},
 {"id":"acme-b17","title":"From a fork","issue_type":"task","status":"open"},
 {"id":"acme-b18","title":"On the main checkout","issue_type":"task","status":"open"},
 {"id":"acme-b19","title":"Left behind","issue_type":"task","status":"open"},
 {"id":"acme-b20","title":"Left with a session","issue_type":"task","status":"open"},
 {"id":"acme-b21","title":"Left and taken","issue_type":"task","status":"open"},
 {"id":"acme-b22","title":"Holds the leftover","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/wts/acme-left-and-taken"}},
 {"id":"acme-b23","title":"Left as a plain folder","issue_type":"task","status":"open"},
 {"id":"acme-b7","title":"Forced","issue_type":"task","status":"in_progress","metadata":{"wb_worktree":"$T/elsewhere"}}]
EOF
git -C "$A" add app .beads; git -C "$A" commit -q -m app; git -C "$A" push -q
# Beta: its own store, untracked; a safe space.
B="$T/beta"; setup_repo "$B"; mkstore "$B"
echo '[{"id":"bee-1","title":"Tidy","issue_type":"task"},{"id":"bee-2","title":"Slow claim","issue_type":"task"}]' > "$B/.beads/fake.json"
# Loc: no origin, no beads.
L="$T/loc"; git init -q -b main "$L"; git -C "$L" config user.email t@example.com
git -C "$L" config user.name t; : > "$L/a"; git -C "$L" add a; git -C "$L" commit -q -m init

cat > "$WORKBENCH_CONFIG" <<EOF
[[space]]
name = "Acme"
root = "$A/app"
worktrees = true
space_key = "acme"
claude_config = "$T/cfg"
gh_account = "acme-bot"
claim_check = '[ -z "\$CC_RC" ] || { echo "cc says no to \$WB_BEAD on \$WB_BRANCH"; exit "\$CC_RC"; }'
on_create = '[ -z "\$HOOK_FAIL" ] || { echo hook-boom; exit 3; }; env | grep ^WB_ | sort > "\$HOOK_OUT"'

[[space]]
name = "Beta"
root = "$B"
worktrees = true
space_key = "beta"
safe = true

[[space]]
name = "Loc"
root = "$L"
worktrees = true
space_key = "loc"
beads = false
EOF
W="$T/wts"   # where worktrees go

# --- a bead, with --space (the launcher's form)
out="$("$NS" acme-a1 --space acme --no-launch 2>&1)"; rc=$?
WT="$W/acme-fix-the-login-page"
assert_eq "bead: exits 0" "$rc" "0"
assert_eq "bead: last line is the project folder" "$(printf '%s\n' "$out" | tail -1)" "WORKTREE_DIR=$WT/app"
assert_eq "bead: bug → fix/ branch from the title" "$(git -C "$WT" rev-parse --abbrev-ref HEAD)" "fix/fix-the-login-page"
assert_contains "bead: claimed, appending to notes" "$(cat "$FAKE_BD_LOG")" \
  "update acme-a1 --claim --append-notes Branch: fix/fix-the-login-page (worktree at $WT) --set-metadata wb_worktree=$WT"
assert_eq "beads: redirect points at the real store" "$(cat "$WT/.beads/redirect")" \
  "$(perl -MFile::Spec -e 'print File::Spec->abs2rel($ARGV[0],$ARGV[1])' "$A/.beads" "$WT")"
assert_eq "beads: the redirect doesn't dirty the worktree" "$(git -C "$WT" status --porcelain)" ""
assert_contains "beads: bd's store is checked from the project folder" "$(cat "$FAKE_BD_LOG")" "where --json"
if [ ! -e "$WT/app/.beads/redirect" ]; then ok "beads: a leftover .beads with no database is skipped"; else bad "beads: redirect went into the leftover app/.beads"; fi
hook="$(cat "$HOOK_OUT")"
assert_contains "hook: WB_SPACE" "$hook" "WB_SPACE=acme"
assert_contains "hook: WB_WORKTREE" "$hook" "WB_WORKTREE=$WT"
assert_contains "hook: WB_PROJECT" "$hook" "WB_PROJECT=$WT/app"
assert_contains "hook: WB_SOURCE" "$hook" "WB_SOURCE=$A/app"
assert_contains "hook: WB_BRANCH" "$hook" "WB_BRANCH=fix/fix-the-login-page"
assert_contains "hook: WB_BEAD" "$hook" "WB_BEAD=acme-a1"
assert_contains "gh: switched to the space's account" "$(cat "$FAKE_GH_LOG")" "auth switch --user acme-bot"

# --- a bead without --space: found by asking each store
out="$("$NS" bee-1 --no-launch 2>&1)"
assert_eq "lookup: found in the second space" "$(printf '%s\n' "$out" | tail -1)" "WORKTREE_DIR=$W/beta-tidy"
assert_eq "lookup: task → feat/" "$(git -C "$W/beta-tidy" rev-parse --abbrev-ref HEAD)" "feat/tidy"
assert_eq "beads: untracked store still gets a clean redirect" "$(git -C "$W/beta-tidy" status --porcelain)" ""
out="$("$NS" acme-a2 --no-launch 2>&1)"
assert_contains "lookup: first space in config order" "$out" "WORKTREE_DIR=$W/acme-add-csv-export/app"
out="$("$NS" zz-9 --no-launch 2>&1)"; rc=$?
assert_eq "unknown id: exit 2" "$rc" "2"
assert_contains "unknown id: lists the keys" "$out" "acme, beta, loc"

# --- exploratory
out="$("$NS" loc Big idea --no-launch 2>&1)"; rc=$?
assert_eq "explore + topic: exits 0 with no origin" "$rc" "0"
assert_eq "explore + topic: branch" "$(git -C "$W/loc-big-idea" rev-parse --abbrev-ref HEAD)" "explore/big-idea"
assert_eq "no origin: starts from local main" "$(git -C "$W/loc-big-idea" log -1 --format=%s)" "init"
out="$("$NS" beta --no-launch 2>&1)"
assert_contains "explore, no topic: timestamp branch" "$out" "on branch explore/20"
out="$("$NS" loc Big idea --no-launch 2>&1)"; rc=$?
assert_eq "existing worktree path: exit 1" "$rc" "1"
assert_contains "existing worktree path: says so" "$out" "already exists"

# --- on_create fails: worktree kept, bead not claimed
: > "$FAKE_BD_LOG"
out="$(HOOK_FAIL=1 "$NS" acme-a3 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "on_create fails: exit 1" "$rc" "1"
assert_contains "on_create fails: hook output shown" "$out" "hook-boom"
assert_contains "on_create fails: says how to remove it" "$out" "end-session --force $W/acme-hook-fails-here"
if [ -d "$W/acme-hook-fails-here" ]; then ok "on_create fails: worktree kept"; else bad "on_create fails: worktree kept"; fi
assert_not_contains "on_create fails: bead not claimed" "$(cat "$FAKE_BD_LOG")" "update"

# --- bd in the worktree finds its own copy of the tracked .beads, not the main store:
# refused before on_create and the claim, worktree kept (wb-zj2)
: > "$FAKE_BD_LOG"; rm -f "$HOOK_OUT"
out="$(FAKE_BD_WHERE=shadow "$NS" acme-a5 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "shadow store: exit 1" "$rc" "1"
assert_contains "shadow store: names the store bd found" "$out" "$W/acme-shadow-store/.beads"
assert_contains "shadow store: names the store it should use" "$out" "$A/.beads"
assert_contains "shadow store: says how to remove it" "$out" "end-session --force $W/acme-shadow-store"
if [ -d "$W/acme-shadow-store" ]; then ok "shadow store: worktree kept"; else bad "shadow store: worktree kept"; fi
if [ ! -e "$HOOK_OUT" ]; then ok "shadow store: on_create not run"; else bad "shadow store: on_create ran"; fi
assert_not_contains "shadow store: bead not claimed" "$(cat "$FAKE_BD_LOG")" "update"
assert_not_contains "shadow store: no WORKTREE_DIR line" "$out" "WORKTREE_DIR="
# can't tell is refused too, and says how to skip the check
for how in fail junk; do
  out="$(FAKE_BD_WHERE=$how "$NS" acme $how where --no-launch 2>&1)"; rc=$?
  assert_eq "bd where $how: exit 1" "$rc" "1"
  assert_contains "bd where $how: says it couldn't tell" "$out" "couldn't tell which bead store"
  assert_contains "bd where $how: says how to skip the check" "$out" "WB_SKIP_STORE_CHECK=1"
done
start=$SECONDS
out="$(WB_BD_TIMEOUT=1 FAKE_BD_WHERE=slow "$NS" acme slow where --no-launch 2>&1)"; rc=$?
took=$((SECONDS - start))
assert_eq "bd where slow: exit 1" "$rc" "1"
if [ "$took" -lt 4 ]; then ok "bd where slow: cut off (${took}s)"; else bad "bd where slow: waited ${took}s"; fi
: > "$FAKE_BD_LOG"
out="$(WB_SKIP_STORE_CHECK=1 FAKE_BD_WHERE=shadow "$NS" acme-a7 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "check skipped: starts" "$rc" "0"
assert_not_contains "check skipped: bd where not run" "$(cat "$FAKE_BD_LOG")" "where"
: > "$FAKE_BD_LOG"
"$NS" loc no store --no-launch >/dev/null 2>&1
assert_not_contains "no store: nothing to check" "$(cat "$FAKE_BD_LOG")" "where"

# --- the main checkout on another branch is never moved
git -C "$A" checkout -q -b side
c="$T/clone"; git clone -q "$A.origin.git" "$c"
git -C "$c" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m ahead
git -C "$c" push -q origin main
before="$(git -C "$A" rev-parse side)"
WB_BIN_DIR="$T/bin" "$NS" acme pull check --no-launch >/dev/null 2>&1
assert_eq "pull: a checkout on another branch is left alone" "$(git -C "$A" rev-parse side)" "$before"
assert_eq "base: the worktree starts from fetched origin/main" "$(git -C "$W/acme-pull-check" log -1 --format=%s)" "ahead"
git -C "$A" checkout -q main
WB_BIN_DIR="$T/bin" "$NS" acme pull main --no-launch >/dev/null 2>&1
assert_eq "pull: the main checkout fast-forwards" "$(git -C "$A" log -1 --format=%s)" "ahead"
assert_eq "pull of another repo: nothing installed" "$(ls -A "$T/bin" 2>/dev/null)" ""

# --- the workbench's own checkout: a pull that moves it re-links its commands (install.sh
# --no-schedule, quietly); a pull that moves nothing runs no install
WB="$T/wbck"; setup_repo "$WB"
cp -R "$REPO/bin" "$REPO/lib" "$REPO/install.sh" "$WB/"
git -C "$WB" add -A; git -C "$WB" commit -q -m wb; git -C "$WB" push -q
printf '\n[[space]]\nname = "Wb"\nroot = "%s"\nworktrees = true\nspace_key = "wb"\nbeads = false\n' "$WB" >> "$WORKBENCH_CONFIG"
c="$T/wbclone"; git clone -q "$WB.origin.git" "$c"
printf '#!/bin/sh\n' > "$c/bin/wb-newthing"; chmod +x "$c/bin/wb-newthing"
git -C "$c" add bin/wb-newthing
git -C "$c" -c user.email=t@example.com -c user.name=t commit -q -m newthing; git -C "$c" push -q origin main
out="$(WB_BIN_DIR="$T/bin" WB_LAUNCH_AGENTS_DIR="$T/agents" "$WB/bin/new-session" wb one --no-launch 2>&1)"; rc=$?
assert_eq "workbench pull: exits 0" "$rc" "0"
assert_eq "workbench pull: the new command is linked" "$(readlink "$T/bin/wb-newthing")" "$WB/bin/wb-newthing"
assert_contains "workbench pull: says so" "$out" "re-linked its commands"
assert_not_contains "workbench pull: install's own output kept quiet" "$out" "linked $T/bin"
if [ ! -e "$T/agents" ]; then ok "workbench pull: launch agents untouched"; else bad "workbench pull: launch agents untouched"; fi
rm -f "$T/bin/wb-spaces"
out="$(WB_BIN_DIR="$T/bin" "$WB/bin/new-session" wb two --no-launch 2>&1)"
if [ ! -e "$T/bin/wb-spaces" ]; then ok "no change pulled: install.sh not run"; else bad "no change pulled: install.sh not run"; fi
assert_not_contains "no change pulled: nothing said" "$out" "re-linked"

# --- gh: already active, or missing
: > "$FAKE_GH_LOG"
FAKE_GH_ACTIVE=acme-bot "$NS" acme gh same --no-launch >/dev/null 2>&1
assert_not_contains "gh: no switch when already active" "$(cat "$FAKE_GH_LOG")" "switch"
out="$(WB_GH=/nonexistent/gh "$NS" acme gh missing --no-launch 2>&1)"; rc=$?
assert_contains "gh missing: warns" "$out" "gh not found"
assert_eq "gh missing: still starts" "$rc" "0"

# --- launching (dry run), safe, nested guard
out="$(WORKBENCH_DRY_RUN=1 "$NS" acme dry run 2>&1)"
assert_contains "launch: config dir and env for the one command" "$(printf '%s\n' "$out" | tail -1)" \
  "DRY-RUN: cd $W/acme-dry-run/app && env CLAUDE_CONFIG_DIR=$T/cfg WB_SPACE_ROOT=$A/app WB_WORKTREE=$W/acme-dry-run claude --settings $T/state/claude-settings.json "
assert_contains "launch: auto mode" "$(printf '%s\n' "$out" | tail -1)" " --permission-mode auto"
assert_not_contains "launch: never skips every prompt" "$out" "dangerously"
assert_not_contains "launch: no bead, no WB_BEAD" "$(printf '%s\n' "$out" | tail -1)" "WB_BEAD="
out="$(WORKBENCH_DRY_RUN=1 "$NS" beta safe one 2>&1)"
assert_contains "safe space: no config dir, prompts on" "$(printf '%s\n' "$out" | tail -1)" "env -u CLAUDE_CONFIG_DIR WB_SPACE_ROOT="
assert_contains "safe space: asks for every action, whatever the account default" "$(printf '%s\n' "$out" | tail -1)" " --permission-mode manual"
assert_not_contains "safe space: no skip flag" "$(printf '%s\n' "$out" | tail -1)" "dangerously"
out="$(WORKBENCH_DRY_RUN=1 "$NS" acme with flag --safe 2>&1)"
assert_not_contains "--safe: no skip flag" "$(printf '%s\n' "$out" | tail -1)" "dangerously"
out="$(CLAUDECODE=1 "$NS" loc nested 2>&1)"; rc=$?
assert_contains "nested: says what to run instead" "$out" "Open a new terminal and run"
assert_not_contains "nested: doesn't start Claude" "$out" "FAKE-CLAUDE"
assert_eq "nested: exits 0" "$rc" "0"

# --- errors
out="$("$NS" --bogus 2>&1)"; rc=$?
assert_eq "unknown flag: exit 2" "$rc" "2"
mkdir -p "$T/plain"; F="$T/nofetch"; git init -q -b main "$F"
git -C "$F" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
git -C "$F" remote add origin "$T/nowhere.git"
printf '[[space]]\nname = "X"\nroot = "%s"\nworktrees = true\nspace_key = "x"\n[[space]]\nname = "F"\nroot = "%s"\nworktrees = true\nspace_key = "f"\n' "$T/plain" "$F" > "$T/bad.toml"
out="$(WORKBENCH_CONFIG="$T/bad.toml" "$NS" x --no-launch 2>&1)"; rc=$?
assert_eq "root not in git: exit 2" "$rc" "2"
assert_contains "root not in git: says so" "$out" "not in a git repo"
out="$(WORKBENCH_CONFIG="$T/bad.toml" "$NS" f --no-launch 2>&1)"; rc=$?
assert_eq "fetch fails: exit 1" "$rc" "1"
assert_contains "fetch fails: says so" "$out" "git fetch origin failed"
if [ -z "$(ls "$W" | grep '^f-')" ]; then ok "fetch fails: nothing created"; else bad "fetch fails: nothing created"; fi
out="$(WORKBENCH_CONFIG="$T/missing.toml" "$NS" acme --no-launch 2>&1)"; rc=$?
assert_eq "no config: exit 2" "$rc" "2"

# --- a space with no store of its own never answers for a store above its repo
P="$T/parent"; mkstore "$P"
echo '[{"id":"p-1","title":"Parent bead","issue_type":"task"}]' > "$P/.beads/fake.json"
O="$P/own"; git init -q -b main "$O"; git -C "$O" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
R="$T/real"; git init -q -b main "$R"; mkstore "$R"; cp "$P/.beads/fake.json" "$R/.beads/"
git -C "$R" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
printf '[[space]]\nname = "Own"\nroot = "%s"\nworktrees = true\nspace_key = "own"\n[[space]]\nname = "Real"\nroot = "%s"\nworktrees = true\nspace_key = "real"\n' "$O" "$R" > "$T/stores.toml"
out="$(WORKBENCH_CONFIG="$T/stores.toml" "$NS" p-1 --no-launch 2>&1)"
assert_eq "store-less space: skipped in the lookup" "$(printf '%s\n' "$out" | tail -1)" "WORKTREE_DIR=$W/real-parent-bead"
out="$(WORKBENCH_CONFIG="$T/stores.toml" "$NS" p-1 --space own --no-launch 2>&1)"; rc=$?
assert_eq "store-less space with --space: refused" "$rc" "2"
assert_contains "store-less space with --space: says why" "$out" "has no bead store"

# --- a claim stuck behind bd's lock doesn't hang the session, and a failed claim stops it
# (wb-03x): bd re-claims an in-progress bead for the same assignee, so the claim is the last
# fence, and a session on a bead it couldn't claim is one nobody else can see
start=$SECONDS
out="$(WB_BD_WRITE_TIMEOUT=1 FAKE_BD_UPDATE_SLEEP=5 "$NS" bee-2 --space beta --no-launch 2>&1)"; rc=$?
took=$((SECONDS - start))
assert_eq "slow claim: exit 1" "$rc" "1"
assert_contains "slow claim: says the claim failed" "$out" "couldn't claim bee-2"
assert_contains "slow claim: says how to remove the worktree" "$out" "end-session --force $W/beta-slow-claim"
assert_not_contains "slow claim: no WORKTREE_DIR line" "$out" "WORKTREE_DIR="
if [ "$took" -lt 4 ]; then ok "slow claim: cut off (${took}s)"; else bad "slow claim: waited ${took}s"; fi
out="$(FAKE_BD_UPDATE_RC=1 "$NS" acme-a4 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "failed claim: exit 1" "$rc" "1"
assert_contains "failed claim: says so" "$out" "couldn't claim acme-a4"
rm -rf "$W/acme-home-folder"; git -C "$A" worktree prune

# --- a bead someone else is building is refused before anything is made (wb-03x)
: > "$FAKE_BD_LOG"
out="$("$NS" acme-b1 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "held: exit 1" "$rc" "1"
assert_contains "held: names the worktree holding it" "$out" "$T/elsewhere"
assert_contains "held: says how to override" "$out" "new-session acme-b1 --force"
if [ ! -e "$W/acme-held-elsewhere" ]; then ok "held: no worktree made"; else bad "held: a worktree was made"; fi
assert_not_contains "held: bead not claimed" "$(cat "$FAKE_BD_LOG")" "update"
out="$("$NS" acme-b3 --no-launch 2>&1)"; rc=$?
assert_eq "held by a claim note (no --space): exit 1" "$rc" "1"
assert_contains "held by a claim note: names the worktree" "$out" "$T/elsewhere"
out="$("$NS" acme-b2 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "held by a worktree that's gone: starts" "$rc" "0"
out="$("$NS" acme-b5 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "in progress with no worktree: starts" "$rc" "0"
assert_contains "in progress with no worktree: says so" "$out" "already in progress"
: > "$FAKE_BD_LOG"
out="$("$NS" acme-b7 --space acme --force --no-launch 2>&1)"; rc=$?
assert_eq "--force: starts" "$rc" "0"
assert_contains "--force: says it didn't check" "$out" "--force"
assert_contains "--force: claims it" "$(cat "$FAKE_BD_LOG")" "update acme-b7 --claim"

# --- an open pull request naming the bead: a cloud run's claim, which bd can't see
PR='[{"number":9,"title":"[acme-b4] cloud run","body":"","headRefName":"claude/x","url":"https://github.com/acme/app/pull/9"}]'
: > "$FAKE_GH_LOG"
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR" "$NS" acme-b4 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR names it: exit 1" "$rc" "1"
assert_contains "PR names it: gives the link" "$out" "https://github.com/acme/app/pull/9"
# its branch has no worktree here: say how to check it out, not --force (an empty worktree from main)
assert_contains "PR names it, no worktree here: says to check out its branch" "$out" "worktree add"
assert_contains "PR names it, no worktree here: ... the PR's branch" "$out" "claude/x"
assert_not_contains "PR names it, no worktree here: no --force" "$out" "--force"
assert_contains "PR names it: open PRs asked for" "$(cat "$FAKE_GH_LOG")" "pr list --state open"
if [ ! -e "$W/acme-named-by-a-pr" ]; then ok "PR names it: no worktree made"; else bad "PR names it: a worktree was made"; fi
# a child's or a longer id's PR, or this branch's own PR, doesn't hold it
OTHERS='[{"number":3,"title":"acme-b4.2 a child","body":"also acme-b45","headRefName":"x","url":"u3"},
 {"number":4,"title":"resume","body":"Closes acme-b4","headRefName":"feat/named-by-a-pr","url":"u4"}]'
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$OTHERS" "$NS" acme-b4 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR for a child, or this branch's own: starts" "$rc" "0"
out="$(WB_PR_CHECK=1 FAKE_GH_PR_RC=1 "$NS" acme-b8 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "gh can't list PRs: exit 1" "$rc" "1"
assert_contains "gh can't list PRs: says how to override" "$out" "--force"
# gh missing or logged out: README lists gh as optional, so the check is skipped with a note
out="$(WB_PR_CHECK=1 WB_GH=/nonexistent/gh "$NS" acme-b9 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "gh missing: PR check skipped, starts" "$rc" "0"
assert_contains "gh missing: says the PR check was skipped" "$out" "open pull requests weren't checked"
out="$(WB_PR_CHECK=1 FAKE_GH_AUTH_RC=1 FAKE_GH_PRS="[{\"title\":\"acme-b10\",\"headRefName\":\"x\",\"url\":\"u\"}]" "$NS" acme-b10 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "gh logged out: PR check skipped, starts" "$rc" "0"
assert_contains "gh logged out: says so" "$out" "open pull requests weren't checked"
: > "$FAKE_GH_LOG"
"$NS" acme-b8 --space acme --no-launch >/dev/null 2>&1
assert_not_contains "PR check: off for an origin that isn't GitHub" "$(cat "$FAKE_GH_LOG")" "pr list"

# --- an open PR naming the bead whose branch has a worktree here (wb-1dr): carry on in it
git -C "$A" branch -q claude/resume origin/main
RW="$T/pr-wt"; git -C "$A" worktree add -q "$RW" claude/resume
RW=$(cd "$RW" && pwd -P)
PR11='[{"number":11,"title":"cloud run","body":"Closes acme-b11","headRefName":"claude/resume","url":"https://github.com/acme/app/pull/11"}]'
: > "$FAKE_BD_LOG"; rm -f "$HOOK_OUT"
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR worktree here: resumes (exit 0)" "$rc" "0"
assert_eq "PR worktree here: last line is its project folder" "$(printf '%s\n' "$out" | tail -1)" "WORKTREE_DIR=$RW/app"
assert_contains "PR worktree here: tells the launcher it's a resume" "$out" "WORKTREE_RESUMED=1"
assert_contains "PR worktree here: says so, with the PR" "$out" "https://github.com/acme/app/pull/11"
if [ ! -e "$W/acme-resumed-in-its-pr" ]; then ok "PR worktree here: no new worktree"; else bad "PR worktree here: a new worktree was made"; fi
assert_contains "PR worktree here: claimed there, on the PR's branch" "$(cat "$FAKE_BD_LOG")" \
  "update acme-b11 --claim --append-notes Branch: claude/resume (worktree at $RW) --set-metadata wb_worktree=$RW"
assert_eq "PR worktree here: beads redirect set up" "$(cat "$RW/.beads/redirect")" \
  "$(perl -MFile::Spec -e 'print File::Spec->abs2rel($ARGV[0],$ARGV[1])' "$A/.beads" "$RW")"
if [ ! -e "$HOOK_OUT" ]; then ok "PR worktree here: on_create not run again"; else bad "PR worktree here: on_create ran"; fi
assert_contains "PR worktree here: says on_create was skipped" "$out" "on_create"
# launched directly: claude --continue when the folder has a conversation, plain claude when not
out="$(WORKBENCH_DRY_RUN=1 WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme 2>&1)"
assert_contains "PR worktree here, launched: starts in it" "$out" "DRY-RUN: cd $RW/app"
assert_not_contains "PR worktree here, no conversation: no --continue" "$out" "--continue"
conv="$T/cfg/projects/$(printf '%s' "$RW/app" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$conv"; : > "$conv/s.jsonl"
out="$(WORKBENCH_DRY_RUN=1 WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme 2>&1)"
assert_contains "PR worktree here, with a conversation: --continue" "$out" "--continue"
# a Claude session live in it: refuse rather than put a second session in its conversation
CFGL="$T/cfg"; mkdir -p "$CFGL/sessions"
printf '99101 1 ttys001 login\n99102 99101 ttys001 -zsh\n99103 99102 ttys001 claude\n' > "$T/psl.out"
printf '{"pid": 99103, "sessionId": "sid", "cwd": "%s/app", "startedAt": 1}' "$RW" > "$CFGL/sessions/99103.json"
: > "$FAKE_BD_LOG"
out="$(FAKE_PS_OUT="$T/psl.out" CLAUDE_CONFIG_DIR="$CFGL" WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR worktree with a live session: exit 1" "$rc" "1"
assert_contains "PR worktree with a live session: says a session is open there" "$out" "session is open"
assert_not_contains "PR worktree with a live session: not claimed" "$(cat "$FAKE_BD_LOG")" "--claim"
rm -f "$CFGL/sessions/99103.json"
# two named PRs with a worktree each: can't pick one
git -C "$A" branch -q claude/other origin/main
RW2="$T/pr-wt2"; git -C "$A" worktree add -q "$RW2" claude/other
PR12='[{"number":12,"title":"acme-b12 one","body":"","headRefName":"claude/resume","url":"u12"},
 {"number":13,"title":"acme-b12 two","body":"","headRefName":"claude/other","url":"u13"}]'
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR12" "$NS" acme-b12 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "two PR worktrees: exit 1" "$rc" "1"
assert_contains "two PR worktrees: names both" "$out" "$RW2"
git -C "$A" worktree remove --force "$RW2"

# --- resume only in a worktree that is the bead's (wb-cq1)
# a PR for other work that only mentions the bead ("blocked by") isn't its: refuse as before wb-1dr
PR13='[{"number":14,"title":"other work","body":"Blocked by acme-b13.","headRefName":"claude/resume","url":"u14"}]'
: > "$FAKE_BD_LOG"
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR13" "$NS" acme-b13 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR only mentions it: exit 1" "$rc" "1"
assert_not_contains "PR only mentions it: no resume" "$out" "WORKTREE_RESUMED"
assert_not_contains "PR only mentions it: not claimed" "$(cat "$FAKE_BD_LOG")" "--claim"
assert_contains "PR only mentions it: gives the link" "$out" "u14"
assert_contains "PR only mentions it: --force starts anyway" "$out" "new-session acme-b13 --force"
assert_not_contains "PR only mentions it: no checkout hint" "$out" "worktree add"
# a closing keyword in the body makes it the bead's
for kw in "Fixes acme-b13" "resolved: acme-b13" "closes ACME-B13"; do
  PRK='[{"number":14,"title":"other words","body":"'"$kw"'","headRefName":"claude/resume","url":"u14"}]'
  out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PRK" "$NS" acme-b13 --space acme --no-launch 2>&1)"; rc=$?
  assert_eq "closing keyword ($kw): resumes" "$rc:$(printf '%s\n' "$out" | tail -1)" "0:WORKTREE_DIR=$RW/app"
done
# the resumed worktree is the PR's, with its work: no end-session --force hint on a failure there
out="$(FAKE_BD_WHERE=shadow WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "resume, store check fails: exit 1" "$rc" "1"
assert_not_contains "resume, store check fails: no end-session hint" "$out" "end-session"
assert_contains "resume, store check fails: says the worktree was left" "$out" "left as it was"
out="$(FAKE_BD_WHERE=fail WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "resume, store can't be told: exit 1" "$rc" "1"
assert_not_contains "resume, store can't be told: no end-session hint" "$out" "end-session"
out="$(FAKE_BD_UPDATE_RC=1 WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "resume, claim fails: exit 1" "$rc" "1"
assert_not_contains "resume, claim fails: no end-session hint" "$out" "end-session"
out="$(CC_RC=1 WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "resume, claim_check refuses: exit 1" "$rc" "1"
assert_not_contains "resume, claim_check refuses: no --force (an empty worktree beside the work)" "$out" "--force"
[ -d "$RW" ] && ok "resume failures: the PR's worktree is still there" || bad "resume failures: the PR's worktree is gone"
# its worktree held by another in-progress bead: not this bead's to carry on in
git -C "$A" branch -q claude/taken origin/main; git -C "$A" worktree add -q "$T/pr-wt3" claude/taken
PR15='[{"number":15,"title":"acme-b14 and more","body":"","headRefName":"claude/taken","url":"u15"}]'
: > "$FAKE_BD_LOG"
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR15" "$NS" acme-b14 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR worktree another bead holds: exit 1" "$rc" "1"
assert_contains "PR worktree another bead holds: names it" "$out" "acme-b15"
assert_not_contains "PR worktree another bead holds: no resume" "$out" "WORKTREE_RESUMED"
assert_not_contains "PR worktree another bead holds: not claimed" "$(cat "$FAKE_BD_LOG")" "--claim"
# its holder can't be told (bd can't list the store): fail closed
: > "$A/.beads/fake-missing"   # bd list fails there; bd show still answers
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR11" "$NS" acme-b11 --space acme --no-launch 2>&1)"; rc=$?
rm -f "$A/.beads/fake-missing"
assert_eq "PR worktree whose holders can't be listed: exit 1" "$rc" "1"
assert_not_contains "PR worktree whose holders can't be listed: no resume" "$out" "WORKTREE_RESUMED"
# opened again after a resume: in progress in the PR's worktree is that same worktree, not a holder
git -C "$A" branch -q claude/again origin/main; git -C "$A" worktree add -q "$T/pr-wt4" claude/again
PR16='[{"number":16,"title":"acme-b16","body":"","headRefName":"claude/again","url":"u16"}]'
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR16" "$NS" acme-b16 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "opened again after a resume: resumes again" "$rc:$(printf '%s\n' "$out" | tail -1)" "0:WORKTREE_DIR=$T/pr-wt4/app"
out="$(WB_PR_CHECK=1 "$NS" acme-b16 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "in progress there, no PR naming it: still refused" "$rc" "1"
# a fork's branch is not the local branch of that name: never a resume; check it out by pull/N/head
PR21='[{"number":21,"title":"acme-b17","body":"","headRefName":"claude/resume","isCrossRepository":true,"url":"u21"}]'
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR21" "$NS" acme-b17 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "fork PR: exit 1" "$rc" "1"
assert_not_contains "fork PR: no resume in a same-named local branch" "$out" "WORKTREE_RESUMED"
assert_contains "fork PR: fetch its pull/N/head" "$out" "pull/21/head"
assert_not_contains "fork PR: no --force" "$out" "--force"
assert_not_contains "fork PR: not 'open it again' (it never resumes)" "$out" "open acme-b17 again"
assert_contains "fork PR: carry on there by hand" "$out" "by hand"
# its branch checked out in the main checkout: git won't add a worktree for it there
PR22='[{"number":22,"title":"acme-b18","body":"","headRefName":"main","url":"u22"}]'
out="$(WB_PR_CHECK=1 FAKE_GH_PRS="$PR22" "$NS" acme-b18 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "PR branch in the main checkout: exit 1" "$rc" "1"
assert_contains "PR branch in the main checkout: says so" "$out" "main checkout"
assert_not_contains "PR branch in the main checkout: no --force" "$out" "--force"
git -C "$A" worktree remove --force "$T/pr-wt3"; git -C "$A" worktree remove --force "$T/pr-wt4"

# --- the bead's own worktree, left behind by an earlier session with no pull request (wb-vz7):
# its path and branch are the ones new-session would make, so carry on in it, behind the same
# guards as a pull request's (a live session, another bead in progress there)
"$NS" acme-b19 --space acme --no-launch >/dev/null 2>&1
LW="$W/acme-left-behind"
: > "$FAKE_BD_LOG"; rm -f "$HOOK_OUT"
out="$("$NS" acme-b19 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "own leftover worktree: resumes (exit 0)" "$rc" "0"
assert_eq "own leftover worktree: last line is its project folder" "$(printf '%s\n' "$out" | tail -1)" "WORKTREE_DIR=$LW/app"
assert_contains "own leftover worktree: tells the launcher it's a resume" "$out" "WORKTREE_RESUMED=1"
assert_contains "own leftover worktree: says it carries on there" "$out" "carrying on there"
assert_not_contains "own leftover worktree: makes nothing" "$out" "creating worktree"
assert_contains "own leftover worktree: claimed there" "$(cat "$FAKE_BD_LOG")" \
  "update acme-b19 --claim --append-notes Branch: feat/left-behind (worktree at $LW)"
if [ ! -e "$HOOK_OUT" ]; then ok "own leftover worktree: on_create not run again"; else bad "own leftover worktree: on_create ran"; fi
# a Claude session live in it: refuse
"$NS" acme-b20 --space acme --no-launch >/dev/null 2>&1
SW20="$W/acme-left-with-a-session"
printf '{"pid": 99103, "sessionId": "sid", "cwd": "%s/app", "startedAt": 1}' "$SW20" > "$CFGL/sessions/99103.json"
: > "$FAKE_BD_LOG"
out="$(FAKE_PS_OUT="$T/psl.out" CLAUDE_CONFIG_DIR="$CFGL" "$NS" acme-b20 --space acme --no-launch 2>&1)"; rc=$?
rm -f "$CFGL/sessions/99103.json"
assert_eq "own leftover with a live session: exit 1" "$rc" "1"
assert_contains "own leftover with a live session: says a session is open there" "$out" "session is open"
assert_not_contains "own leftover with a live session: not claimed" "$(cat "$FAKE_BD_LOG")" "--claim"
# another bead in progress there: it's that bead's worktree now
WB_PR_CHECK=0 "$NS" acme-b21 --space acme --no-launch >/dev/null 2>&1
: > "$FAKE_BD_LOG"
out="$("$NS" acme-b21 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "own leftover another bead holds: exit 1" "$rc" "1"
assert_contains "own leftover another bead holds: names it" "$out" "acme-b22"
assert_not_contains "own leftover another bead holds: not claimed" "$(cat "$FAKE_BD_LOG")" "--claim"
# --force skips those guards, so it never resumes: still refused
out="$("$NS" acme-b19 --space acme --force --no-launch 2>&1)"; rc=$?
assert_eq "own leftover, --force: refused" "$rc:$(printf '%s' "$out" | grep -c 'already exists')" "1:1"
# the path is there but isn't a worktree on the bead's branch: refused as before
mkdir -p "$W/acme-left-as-a-plain-folder"
out="$("$NS" acme-b23 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "path that isn't its worktree: exit 1" "$rc" "1"
assert_contains "path that isn't its worktree: says so" "$out" "already exists"
assert_not_contains "path that isn't its worktree: no resume" "$out" "WORKTREE_RESUMED"

# --- the space's own claim_check, with the bead and branch
out="$(CC_RC=1 "$NS" acme-b6 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "claim_check refuses: exit 1" "$rc" "1"
assert_contains "claim_check refuses: its output, with WB_BEAD and WB_BRANCH" "$out" "cc says no to acme-b6 on feat/space-check"
assert_contains "claim_check refuses: says how to override" "$out" "new-session acme-b6 --force"
if [ ! -e "$W/acme-space-check" ]; then ok "claim_check refuses: no worktree made"; else bad "claim_check refuses: a worktree was made"; fi
out="$(CC_RC=2 "$NS" acme-b6 --space acme --no-launch 2>&1)"; rc=$?
assert_eq "claim_check can't tell (exit 2): refused too" "$rc" "1"
out="$(CC_RC=1 "$NS" acme cc explore --no-launch 2>&1)"; rc=$?
assert_eq "claim_check: not run without a bead" "$rc" "0"

# --- a branch an earlier end-session kept is picked up again, not an error
git -C "$L" branch explore/kept
out="$("$NS" loc kept --no-launch 2>&1)"; rc=$?
assert_eq "kept branch: starts" "$rc" "0"
assert_contains "kept branch: says it reuses it" "$out" "reusing branch explore/kept"
assert_eq "kept branch: the worktree is on it" "$(git -C "$W/loc-kept" rev-parse --abbrev-ref HEAD)" "explore/kept"

# --- spaces in paths: everything works, and printed commands are quoted
SW="$T/wt dir"
out="$(WB_WORKTREES_DIR="$SW" WORKBENCH_DRY_RUN=1 "$NS" acme spaced 2>&1)"; rc=$?
assert_eq "space in path: starts" "$rc" "0"
assert_eq "space in path: hook saw the project" "$(grep '^WB_PROJECT=' "$HOOK_OUT")" "WB_PROJECT=$SW/acme-spaced/app"
assert_eq "space in path: redirect resolves" "$(cd "$SW/acme-spaced" && cd "$(cat .beads/redirect)" && pwd -P)" "$A/.beads"
assert_contains "space in path: DRY-RUN line is quoted" "$(printf '%s\n' "$out" | tail -1)" \
  "DRY-RUN: cd $(printf '%q' "$SW/acme-spaced/app") && env $(printf '%q' "CLAUDE_CONFIG_DIR=$T/cfg") WB_SPACE_ROOT=$A/app $(printf '%q' "WB_WORKTREE=$SW/acme-spaced") claude --settings "
out="$(WB_WORKTREES_DIR="$SW" CLAUDECODE=1 "$NS" loc spaced too 2>&1)"
assert_contains "space in path: nested guard's cd line is quoted" "$out" "cd $(printf '%q' "$SW/loc-spaced-too")"
# --- the claim records the worktree with ~ for the home folder: the login name is a private word
: > "$FAKE_BD_LOG"
HOME="$T" "$NS" acme-a4 --space acme --no-launch >/dev/null 2>&1
assert_contains "home folder: the claim note and link use ~" "$(cat "$FAKE_BD_LOG")" \
  "(worktree at ~/wts/acme-home-folder) --set-metadata wb_worktree=~/wts/acme-home-folder"
finish
