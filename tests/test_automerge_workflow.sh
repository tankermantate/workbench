#!/usr/bin/env bash
# The repo's own auto-merge (wb-aw5): a pull request from this repo merges itself once the
# required tests check passes. GitHub does the merge; workbench and Claude never do.
source "$(dirname "$0")/lib.sh"
W="$(dirname "$0")/../.github/workflows/automerge.yml"
y="$(cat "$W" 2>/dev/null)"
assert_contains "the workflow exists" "$y" "name: automerge"
assert_contains "runs on pull requests" "$y" "pull_request:"
assert_not_contains "never pull_request_target (a fork's PR must not get a write token)" "$y" "pull_request_target"
assert_contains "only for branches of this repo, not forks" "$y" "github.event.pull_request.head.repo.full_name == github.repository"
assert_contains "not for drafts" "$y" "!github.event.pull_request.draft"
assert_contains "a 'hold' label keeps it open" "$y" "'hold'"
assert_contains "turns on GitHub's auto-merge, which waits for the required checks" "$y" "gh pr merge --auto"
assert_contains "labelling 'hold' later turns it off again" "$y" "--disable-auto"
assert_not_contains "never merges past the checks" "$y" "--admin"
finish
