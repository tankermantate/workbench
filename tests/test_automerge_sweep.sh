#!/usr/bin/env bash
# scripts/automerge-sweep (wb-8qd): run from main on a schedule and on each push to main, it turns
# auto-merge on for open pull requests that never got it (pull_request workflows come from the
# PR's own snapshot, so one opened before automerge.yml never runs it) and labels the ones that
# conflict with main, which GitHub's auto-merge otherwise waits on forever without a word.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
SW="$REPO/scripts/automerge-sweep"
export WB_GH="$REPO/tests/fake/gh" FAKE_GH_LOG="$T/gh.log" FAKE_GH_BODIES="$T/bodies"
pr() { printf '{"number":%s,"isDraft":%s,"isCrossRepository":%s,"labels":[%s],"autoMergeRequest":%s,"mergeable":"%s"}' "$@"; }
L() { printf '{"name":"%s"}' "$1"; }
export FAKE_GH_PRS="[$(pr 40 false false '' null MERGEABLE),$(pr 38 false false '' '{"mergeMethod":"MERGE"}' MERGEABLE),$(pr 31 false false '' null CONFLICTING),$(pr 30 false false "$(L conflicts-with-main)" null CONFLICTING),$(pr 29 false false "$(L conflicts-with-main)" '{"mergeMethod":"MERGE"}' MERGEABLE),$(pr 20 false false "$(L hold)" null MERGEABLE),$(pr 21 true false '' null MERGEABLE),$(pr 22 false true '' null MERGEABLE),$(pr 23 false false '' null UNKNOWN)]"
out=$("$SW" --repo acme/app 2>&1); rc=$?
g="$(cat "$T/gh.log")"
assert_eq "exits 0" "$rc" "0"
assert_contains "lists the repo's open pull requests" "$g" "pr list --repo acme/app --state open"
assert_contains "turns auto-merge on where it's off" "$g" "pr merge 40 --auto --merge --repo acme/app"
assert_not_contains "leaves it alone where it's on" "$g" "pr merge 38"
assert_contains "labels a conflicting one" "$g" "pr edit 31 --repo acme/app --add-label conflicts-with-main"
assert_contains "and says why and what to do, once" "$(cat "$T/bodies")" "git merge origin/main"
assert_not_contains "a conflicting one gets no auto-merge call" "$g" "pr merge 31"
assert_not_contains "already labelled: no second label or comment" "$g" "pr edit 30"
assert_not_contains "already labelled: nor a comment" "$g" "pr comment 30"
assert_contains "label taken off once it merges cleanly" "$g" "pr edit 29 --repo acme/app --remove-label conflicts-with-main"
for n in 20 21 22; do assert_not_contains "hold, drafts and forks are left alone (#$n)" "$g" " $n "; done
assert_not_contains "mergeability not known yet: left for the next run" "$g" " 23 "
assert_not_contains "never merges past the checks" "$g" "--admin"
assert_contains "says what it did" "$out" "#31"
finish
