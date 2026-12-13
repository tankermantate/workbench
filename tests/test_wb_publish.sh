#!/usr/bin/env bash
# Publish a space to GitHub (wb-kvx.24.4): lib/wb_publish.py, bin/wb-publish, the work screen's
# ✦ publish row and + new space's "something to ship".
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
T="$(cd "$T" && pwd -P)"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export WB_GH="$REPO/tests/fake/gh" FAKE_GH_LOG="$T/gh.log" FAKE_GH_REMOTES="$T/remotes" FAKE_GH_ACTIVE=octo
mkdir -p "$T/remotes" "$T/start"
P="$REPO/bin/wb-publish"

# A tool space with the process section, one already published, one inside another repo
mk() { git init -q -b main "$1" && printf '%s\n' "${2:-hello}" > "$1/CLAUDE.md" && git -C "$1" add CLAUDE.md && git -C "$1" commit -qm init; }
mk "$T/My App" "$(cat "$REPO/lib/new-space-templates/CLAUDE.md")"
mk "$T/plain"
setup_repo "$T/pub"
mkdir -p "$T/pub/sub"
git init -q -b main "$T/empty"
mkdir -p "$T/nogit"
export WORKBENCH_CONFIG="$T/spaces.toml"
cat > "$WORKBENCH_CONFIG" <<EOF
[[space]]
name = "My App"
root = "$T/My App"
beads = false
worktrees = true
space_key = "myapp"

[[space]]
name = "Plain"
root = "$T/plain"
beads = false
worktrees = true
space_key = "plain"
gh_account = "acme-bot"

[[space]]
name = "Pub"
root = "$T/pub"
beads = false

[[space]]
name = "Sub"
root = "$T/pub/sub"
beads = false

[[space]]
name = "Empty"
root = "$T/empty"
beads = false

[[space]]
name = "NoGit"
root = "$T/nogit"
beads = false
EOF

# --- refusals: each says why, makes nothing, and never reaches gh repo create ---
: > "$FAKE_GH_LOG"
out="$("$P" "$T/pub" 2>&1 </dev/null)"; rc=$?
assert_eq "already has origin: exit 1" "$rc" "1"
assert_contains "already has origin: says so" "$out" "already published: origin is $T/pub.origin.git"
out="$("$P" "$T/pub/sub" 2>&1 </dev/null)"
assert_contains "a folder inside a repo: names the repo" "$out" "inside the repository at $T/pub"
out="$("$P" "$T/empty" 2>&1 </dev/null)"
assert_contains "no commits: says so" "$out" "no commits yet"
out="$("$P" "$T/nogit" 2>&1 </dev/null)"
assert_contains "not git: says so" "$out" "isn't a git repository"
out="$("$P" "$T/start" 2>&1 </dev/null)"
assert_contains "not a space: says so" "$out" "isn't a space in spaces.toml"
git -C "$T/My App" switch -q -c feat/x
out="$("$P" "$T/My App" 2>&1 </dev/null)"
assert_contains "on a task branch: refuses, never pushes one as the default" "$out" "on feat/x, not main"
git -C "$T/My App" switch -q main
out="$(FAKE_GH_AUTH_RC=1 "$P" "$T/My App" 2>&1 </dev/null)"
assert_contains "gh logged out: says how to log in" "$out" "gh isn't logged in to GitHub (gh auth login"
assert_not_contains "refusals never create a repo" "$(cat "$FAKE_GH_LOG")" "repo create"

# --- what it would make ---
out="$("$P" "$T/My App" --check 2>&1)"; rc=$?
assert_eq "--check: exit 0" "$rc" "0"
assert_contains "--check: owner/name, the name made GitHub-safe" "$out" "a private GitHub repository octo/My-App, from $T/My App"
assert_contains "--check: pushes main" "$out" "pushes main"
assert_contains "--check: says sessions switch to pull requests" "$out" "open a pull request"
# gh also logged in to another host (Enterprise) listed first: the owner is github.com's account
out="$(FAKE_GH_OTHER_HOST=ghe.acme.example FAKE_GH_OTHER_ACCOUNT=acme-ent "$P" "$T/My App" --check 2>&1)"
assert_contains "another host: the owner is github.com's active account" "$out" "repository octo/My-App"
assert_not_contains "another host: never its account" "$out" "acme-ent"
out="$("$P" "$T/plain" --check 2>&1)"
assert_contains "gh_account: the repo goes under the space's account" "$out" "acme-bot/Plain"
assert_contains "no process section: says sessions won't change" "$out" "no workbench process section"

# --- the confirm: Enter and n make nothing ---
: > "$FAKE_GH_LOG"
out="$(printf '\n' | "$P" "$T/My App" 2>&1)"; rc=$?
assert_eq "Enter is no: exit 1" "$rc" "1"
assert_contains "Enter is no: nothing made" "$out" "nothing made; publish later from its work screen"
out="$(printf 'n\n' | "$P" "$T/My App" 2>&1)"
assert_not_contains "n: no repo create" "$(cat "$FAKE_GH_LOG")" "repo create"

# --- yes: made, pushed, origin set ---
out="$(printf 'y\n' | "$P" "$T/My App" 2>&1)"; rc=$?
assert_eq "y: exit 0" "$rc" "0"
assert_contains "y: gh makes it private from the folder, as origin, pushed" "$(cat "$FAKE_GH_LOG")" \
  "repo create octo/My-App --private --source $T/My App --remote origin --push"
assert_contains "y: says where" "$out" "My App is on GitHub: $T/remotes/octo_My-App"
assert_eq "y: main is on the remote" "$(git -C "$T/remotes/octo_My-App.git" rev-parse main)" "$(git -C "$T/My App" rev-parse main)"
out="$("$P" "$T/My App" --check 2>&1)"
assert_contains "and now it's published" "$out" "already published"

# gh_account: its token, not the active account's
: > "$FAKE_GH_LOG"
"$P" "$T/plain" --yes >/dev/null 2>&1
assert_contains "gh_account: gh runs with that account's token" "$(cat "$FAKE_GH_LOG")" "token=tok-acme-bot"

# gh fails (a name taken): the reason, and nothing claimed
mk "$T/taken"
cat >> "$WORKBENCH_CONFIG" <<EOF

[[space]]
name = "Taken"
root = "$T/taken"
beads = false
EOF
out="$(FAKE_GH_REPO_CREATE_RC=1 FAKE_GH_REPO_CREATE_ERR='GraphQL: Name already exists on this account (createRepository)' \
  "$P" "$T/taken" --yes 2>&1)"; rc=$?
assert_eq "name taken: exit 1" "$rc" "1"
assert_contains "name taken: says so plainly" "$out" "GitHub already has a repository called octo/Taken"

# --- the work screen offers it only where it would work: a repo's top, a commit, no origin ---
NS() { python3 -c "import sys; sys.path.insert(0, '$REPO/lib'); import wb_publish as p; print(p.offerable(sys.argv[1]))" "$1"; }
assert_eq "offerable: unpublished repo" "$(NS "$T/taken")" "True"
assert_eq "offerable: not once published" "$(NS "$T/My App")" "False"
assert_eq "offerable: not inside another repo" "$(NS "$T/pub/sub")" "False"
assert_eq "offerable: not with no commits" "$(NS "$T/empty")" "False"
assert_eq "offerable: not without git" "$(NS "$T/nogit")" "False"

# Through the launcher: Taken is space 6 (not a worktree space: no row); a worktree space gets it
mk "$T/tool" "$(cat "$REPO/lib/new-space-templates/CLAUDE.md")"
cat > "$WORKBENCH_CONFIG" <<EOF
[[space]]
name = "Tool"
root = "$T/tool"
beads = false
worktrees = true
space_key = "tool"

[[space]]
name = "Taken"
root = "$T/taken"
beads = false
EOF
L() { (cd "$T/start" && WORKBENCH_DRY_RUN=1 WB_NO_FZF=1 zsh -f -c "source '$REPO/shell/workbench.zsh'; launch; print \"AFTER rc=\$? PWD=\$PWD\"" 2>&1); }
out="$(printf '2\nq\nq\n' | L)"
assert_not_contains "work screen: no publish row for a space without branches" "$out" "publish to GitHub"
: > "$FAKE_GH_LOG"
out="$(printf '1\n2\ny\n\nq\n' | L)"
assert_contains "work screen: a worktree space offers ✦ publish to GitHub" "$out" "2)  ✦ publish to GitHub"
assert_contains "work screen: choosing it asks, then publishes" "$(cat "$FAKE_GH_LOG")" "repo create octo/Tool --private"
assert_contains "work screen: says it's done" "$out" "Tool is on GitHub"
assert_eq "work screen: back on the work screen" "$(printf '%s\n' "$out" | grep -c 'something new')" "2"
assert_eq "work screen: ... without the row now" "$(printf '%s\n' "$out" | grep -c 'publish to GitHub')" "1"
assert_contains "work screen: q then leaves a shell where it was" "$out" "AFTER rc=0 PWD=$T/start"

# --- + new space: "something to ship" is a tool, then publish (asked) ---
cat > "$T/bd-stub" <<'EOF'
#!/bin/sh
[ "$1" = init ] || exit 0
mkdir -p .beads && : > .beads/config.yaml
git add -A 2>/dev/null; git commit -qm "bd init" --allow-empty
EOF
chmod +x "$T/bd-stub"
mkdir -p "$T/dev"
: > "$FAKE_GH_LOG"
out="$(printf '3\nShipit\ny\ny\n' | WB_BD="$T/bd-stub" WB_NEW_SPACE_PARENT="$T/dev" "$REPO/bin/wb-new-space" 2>&1)"; rc=$?
assert_contains "new space: offers something to ship" "$out" "3) something to ship"
assert_eq "new space: ship: exit 0" "$rc" "0"
assert_eq "new space: ship: the folder is the last line" "$(printf '%s\n' "$out" | tail -1)" "$T/dev/Shipit"
assert_eq "new space: ship: a worktree space" "$("$REPO/bin/wb-spaces" | awk -F'\t' '$1=="Shipit"{print $5}')" "1"
assert_contains "new space: ship: published" "$(cat "$FAKE_GH_LOG")" "repo create octo/Shipit --private"
# declining the publish still keeps the new space
out="$(printf '3\nLater\ny\nn\n' | WB_BD="$T/bd-stub" WB_NEW_SPACE_PARENT="$T/dev" "$REPO/bin/wb-new-space" 2>&1)"; rc=$?
assert_eq "new space: ship declined: still made (exit 0)" "$rc" "0"
assert_contains "new space: ship declined: says how to publish later" "$out" "publish later from its work screen"
assert_eq "new space: ship declined: no origin" "$(git -C "$T/dev/Later" remote)" ""

finish
