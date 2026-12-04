#!/usr/bin/env bash
# wb-ship's review step (.workbench/review.toml): the gate before the push and an AI review posted
# on the pull request as a comment. Neither decides a merge: wb-ship never merges.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
T="$(cd "$T" && pwd -P)"
S="$REPO/bin/wb-ship"
unset WB_SHIP_TTY FAKE_GH_PRS FAKE_GH_REPO FAKE_GH_CHECKS_FILE FAKE_GH_MERGE_RC FAKE_GH_VIEW FAKE_CLAUDE_RC FAKE_CLAUDE_SLEEP
export WORKBENCH_CONFIG="$T/spaces.toml" WB_SHIP_INTERVAL=0 WB_SHIP_GRACE=0 FAKE_GH_LOG="$T/gh.log"
export WB_REVIEW_DIR="$T/reviews" WB_CLAUDE="$REPO/tests/fake/claude" FAKE_CLAUDE_LOG="$T/claude.log" FAKE_GH_BODIES="$T/bodies"
printf '[[space]]\nname = "Acme"\nroot = "%s"\nworktrees = true\nspace_key = "acme"\n' "$T/r" > "$WORKBENCH_CONFIG"
wt() { local p="$1-wt-$(printf '%s' "$2" | tr / -)"; git -C "$1" worktree add -q -b "$2" "$p" main; printf '%s\n' "$p"; }
put() { mkdir -p "$(dirname "$1/$2")"; echo "${3:-x}" > "$1/$2"; git -C "$1" add "$2"; git -C "$1" commit -q -m "change $2"; }
checks() { printf '%s\n' "$@" > "$T/checks"; export FAKE_GH_CHECKS_FILE="$T/checks"; }
GREEN_JSON='[{"name":"tests","bucket":"pass","link":"https://ci/1"}]'
log() { cat "$T/gh.log" 2>/dev/null; }
bodies() { cat "$T/bodies" 2>/dev/null; }
calls() { [ -f "$T/claude.log" ] && wc -l < "$T/claude.log" | tr -d ' ' || echo 0; }
fresh() { rm -rf "$T/gh.log" "$T/bodies" "$T/claude.log" "$WB_REVIEW_DIR"; checks "$GREEN_JSON"; }
# What claude -p --output-format json prints, around the reviewer's own JSON answer.
answer() { python3 -c 'import json, sys; print(json.dumps({"type": "result", "is_error": False, "result": sys.argv[1]}))' "$1"; }
CLEAN=$(answer '{"summary": "Adds a note to the docs.", "findings": []}')
export FAKE_CLAUDE_REVIEW="$CLEAN"

h="$T/r"; setup_repo "$h"; mkstore "$h"
mkdir -p "$h/.workbench"
cat > "$h/.workbench/review.toml" <<'EOF'
gate = "test ! -e LEAK || { echo 'leak: LEAK names something private'; exit 1; }"

[[guard]]
risk = "could lose work"
check = "nothing is removed unless it is merged and clean"
paths = ["bin/end-session", "lib/session.sh"]

[[guard]]
risk = "could break an install"
check = "a fresh install.sh run still works"
paths = ["install.sh", "lib/launchd/**"]
EOF
git -C "$h" add .workbench; git -C "$h" commit -q -m "review config"; git -C "$h" push -q origin main

# ---- green, a clean review: the review posted, nothing merged
fresh; w=$(wt "$h" feat/docs); put "$w" docs/note.md; sha=$(git -C "$w" rev-parse HEAD)
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "green, clean review: exits 0" "$rc" "0"
assert_not_contains "merged nothing" "$(log)" "pr merge"
assert_contains "the review is posted as a comment" "$(bodies)" "== comment"
assert_contains "... marked with the commit it reviewed" "$(bodies)" "<!-- wb-review sha=$sha -->"
assert_contains "... with the reviewer's summary" "$(bodies)" "Adds a note to the docs."
assert_contains "... and no findings" "$(bodies)" "No findings"
assert_not_contains "no brief written into the pull request" "$(bodies)" "== edit"
assert_contains "says how the review went" "$out" "AI review: 0 finding(s)"
a=$(head -1 "$T/claude.log")
assert_contains "reviewer: print mode" "$a" '"-p"'
assert_contains "reviewer: a fresh session, never saved" "$a" "--no-session-persistence"
assert_contains "reviewer: refuses what no rule allows" "$a" '"dontAsk"'
assert_contains "reviewer: read-only tools" "$a" '"--tools", "Read,Grep,Glob"'
assert_contains "reviewer: no settings of the session that wrote it" "$a" '"--setting-sources", ""'
assert_not_contains "reviewer: never skips permissions" "$a" "dangerously"
assert_contains "reviewer: runs in the worktree" "$a" "\"cwd\": \"$w\""
d=$(ls "$WB_REVIEW_DIR")
assert_contains "the diff it reviewed is the branch against main" "$(cat "$WB_REVIEW_DIR/$d/diff.patch")" "docs/note.md"

# ---- run again on the same commit: no second review, no second comment
rm -f "$T/bodies"; checks "$GREEN_JSON"
FAKE_GH_VIEW="{\"body\":\"\",\"comments\":[{\"body\":\"<!-- wb-review sha=$sha -->\\nold\"}]}" "$S" "$w" >/dev/null 2>&1
assert_eq "same commit: the review isn't run twice" "$(calls)" "1"
assert_not_contains "same commit: no second comment" "$(bodies)" "== comment"

# ---- a path the old guards named: no brief, no waiting, nothing merged
fresh; w=$(wt "$h" feat/risky); put "$w" bin/end-session
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "an old guarded path: exits 0 like any other" "$rc" "0"
assert_not_contains "... no brief" "$(bodies)" "== edit"
assert_not_contains "... merged nothing" "$(log)" "pr merge"
assert_contains "... warns the guards are no longer read" "$out" "guard"

# ---- findings and failures are reported, and decide nothing
fresh; w=$(wt "$h" feat/found); put "$w" docs/d.md
out=$(FAKE_CLAUDE_REVIEW=$(answer '{"summary": "One bug.", "findings": [{"severity": "important", "file": "docs/d.md", "line": 1, "summary": "the link is wrong"}]}') "$S" "$w" 2>&1); rc=$?
assert_eq "an important finding: exits 0" "$rc" "0"
assert_contains "... the finding is posted" "$(bodies)" 'docs/d.md:1'
assert_contains "... and reported" "$out" "1 important"
assert_not_contains "... merged nothing" "$(log)" "pr merge"
fresh; out=$(FAKE_CLAUDE_RC=1 "$S" "$w" 2>&1); rc=$?
assert_eq "the review failed: exits 0" "$rc" "0"
assert_contains "... and says the review didn't finish" "$out" "didn't finish"
assert_not_contains "... no comment" "$(bodies)" "== comment"
fresh; out=$(FAKE_CLAUDE_REVIEW=$(answer 'I read the diff; writing up the review now.

{"summary": "Fine after a preamble.", "findings": []}') "$S" "$w" 2>&1)
assert_contains "a line of prose before the JSON: still read and posted" "$(bodies)" "Fine after a preamble."
fresh; out=$(FAKE_CLAUDE_REVIEW=$(answer 'I looked, it seems fine') "$S" "$w" 2>&1)
assert_contains "an answer that isn't the JSON asked for: said" "$out" "JSON"
fresh; out=$(FAKE_CLAUDE_REVIEW=$(answer '{"summary": "Matches what Acme does.", "findings": []}') "$S" "$w" 2>&1)
assert_not_contains "a review naming something private isn't posted on the public pull request" "$(bodies)" "Acme"
assert_contains "... says so" "$out" "private"
fresh; out=$(FAKE_GH_VIEW='not json' "$S" "$w" 2>&1)
assert_contains "the pull request can't be read: says the review wasn't posted" "$out" "wasn't posted"

# ---- the review still running at the deadline: exit 11, and the next run picks it up
fresh; out=$(FAKE_CLAUDE_SLEEP=3 "$S" --wait=1 "$w" 2>&1); rc=$?
assert_eq "review still running: exits 11" "$rc" "11"; assert_contains "... says so" "$out" "review"
sleep 3; checks "$GREEN_JSON"; rm -f "$T/bodies"
FAKE_CLAUDE_SLEEP=3 "$S" "$w" >/dev/null 2>&1; rc=$?
assert_eq "the next run uses the finished review: exits 0" "$rc" "0"
assert_eq "... without starting another" "$(calls)" "1"
assert_contains "... and posts it" "$(bodies)" "== comment"

# ---- no review.toml: no gate, no review
n="$T/n"; setup_repo "$n"; mkstore "$n"
printf '[[space]]\nname = "Acme"\nroot = "%s"\nworktrees = true\nspace_key = "acme"\n' "$n" > "$WORKBENCH_CONFIG"
fresh; w=$(wt "$n" feat/plain); put "$w" docs/e.md
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "no review.toml: exits 0" "$rc" "0"
assert_eq "... runs no review" "$(calls)" "0"
assert_not_contains "... posts nothing" "$(bodies)" "=="
fresh; w=$(wt "$n" feat/own-rules); mkdir -p "$w/.workbench"; printf 'gate = "false"\n' > "$w/.workbench/review.toml"
git -C "$w" add .workbench; git -C "$w" commit -q -m "own rules"
"$S" "$w" >/dev/null 2>&1; assert_eq "a branch can't bring its own review.toml: main's copy counts" "$?" "0"
assert_eq "... so no review either" "$(calls)" "0"
mkdir -p "$n/.workbench"; printf 'gate = [' > "$n/.workbench/review.toml"
git -C "$n" add .workbench; git -C "$n" commit -q -m bad; git -C "$n" push -q origin main
fresh; w=$(wt "$n" feat/after-bad); put "$w" docs/f.md
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "an unreadable review.toml: refused, as its gate can't be run" "$rc" "1"; assert_contains "... and says so" "$out" "review.toml"
assert_eq "... nothing pushed" "$(git -C "$n" ls-remote origin refs/heads/feat/after-bad)" ""
printf '[[space]]\nname = "Acme"\nroot = "%s"\nworktrees = true\nspace_key = "acme"\n' "$h" > "$WORKBENCH_CONFIG"

# ---- the gate runs before the push: a failure publishes nothing
fresh; w=$(wt "$h" feat/leaky); put "$w" LEAK
out=$("$S" "$w" 2>&1); rc=$?
assert_eq "gate fails: refused" "$rc" "1"; assert_contains "... with its output" "$out" "names something private"
assert_eq "... nothing pushed" "$(git -C "$h" ls-remote origin refs/heads/feat/leaky)" ""
assert_not_contains "... no pull request" "$(log)" "pr create"
finish
