# wb-ship: the steps after the commit

Status: built, November 2026 (wb-kvx.7, vision gap 7); the gate and AI review, wb-kvx.18 (gap 14).
December 2026 (wb-6lr): it never merges. Merging is GitHub's and the repo's.

## Why

A worktree session ended at the commit. Pushing, opening the pull request, watching CI and
merging were left to the user, or to whatever a space's own instructions told Claude, so every
space did it differently and nothing stopped a merge on red or of a commit nobody approved.
`end-session` already refuses to lose work; `wb-ship` is the step before it.

It used to merge too, on the owner's `--yes=<sha>`, or by itself for what `review.toml`'s guards
called low risk. That put merge policy on the Mac, where cloud runs and a repo's own workflows
never pass through it, so a repo had two merge rules and GitHub recorded neither. The yes, given
in chat, left no trail either: `gh` merged as the same account sessions use, so `mergedBy`
couldn't tell an approved merge from a self-merge. And its gates repeated what the repo already
decides (`before_end` at merge time repeating a required CI check, the guards repeating a repo's
own path-tier map), free to drift from it. workbench tracks work and organises projects; testing,
release and merge policy belong to the repo and GitHub. So `wb-ship` now stops at a report
(wb-6lr).

## What it does

`wb-ship [<worktree>] [--wait=<secs>]`, in the
worktree by default:

1. **Refuses** on the default branch, a detached HEAD, uncommitted changes, or no `origin`.
   With every commit already on `origin/<default>`, it says there's nothing to ship (exit 0),
   noting on the bead a merged pull request from the branch whose head is HEAD, if there is one (see 8).
   `--yes`, `--ask` and `--method` are gone: passing one is a usage error (exit 2) that says
   wb-ship never merges.
2. **Space**: the worktree space on this repo, picked as `end-session` picks it. Its
   `gh_account` is switched to first, as `new-session` does. That's a switch, not a per-call
   token, because `git push` authenticates through gh's credential helper, which follows the
   active account. Its bead is the one linked to the worktree (`wb-backlog claimed`).
3. **Already merged**: a merged pull request from the branch into the default branch whose
   head is HEAD means it's done (exit 0, with the leaving line below), and the merge is noted on
   the bead (see 8). gh failing to list pull requests is a refusal.
4. **Push**: first, `git merge-tree --write-tree --name-only HEAD origin/<default>`: a branch that
   conflicts with the default branch stops here, naming the files and the fix (merge
   `origin/<default>` in, never rebase), exit 12, nothing pushed (wb-ykl). GitHub runs no checks
   on a conflicting pull request and its auto-merge waits on one forever without a word. Then
   `git push -u origin <branch>`, never forced. A rejected push stops everything.
5. **Pull request**: the open one from this branch into the default branch is reused, else
   `gh pr create --base <default> --head <branch> --fill`. A merged one behind HEAD, or a closed
   one, doesn't block a new one. Opening it is noted on the bead.
6. **CI**: `gh pr checks <n> --json name,bucket,link`, every `WB_SHIP_INTERVAL` seconds (10) for
   up to `--wait` seconds, counted from wb-ship's start (540: Claude's Bash tool stops a
   command at 10 minutes at most). `pass` and
   `skipping` count as passing; `fail` and `cancel` are red; anything else is pending. Checks
   often register a little after the push, so "no checks reported" counts as pending for
   `WB_SHIP_GRACE` seconds (60). After that, a pull request with no checks has no CI, which is
   said and then treated as green. `gh pr checks` reads whatever GitHub has as the pull
   request's head and names no commit, and just after a push that can still be the previous
   commit, green. So each poll first reads `gh pr view <n> --json headRefOid`: until it's HEAD
   (or when gh can't say), the checks aren't HEAD's and it waits, never green and never "no CI";
   the grace period starts only once GitHub has HEAD. Still so at the deadline is exit 11,
   saying GitHub hasn't shown the commit yet.
7. **Report.** Once CI is green (or there is none) and the review, if any, is posted, it reads
   `gh pr view <n> --json state,mergedBy,labels,reviewDecision,autoMergeRequest,mergeable,mergeStateStatus,url`
   and prints the labels as they are (a repo's own tiers, say: wb-ship doesn't read their meaning),
   the review decision, whether auto-merge is on (or that it's off, so nothing merges it on its
   own), and a BLOCKED, BEHIND or UNSTABLE merge state. One that conflicts (main moved after the
   push) is exit 12 with the same fix as step 4. It ends by saying the pull request is green and open,
   that merging is GitHub's (the repo's required checks, its own auto-merge, or a person on
   GitHub) with its link, and that the worktree goes once it's merged. Exit 0.
8. **Merged.** wb-ship never merges, but it notices: when the pull request is merged by the time
   it reports, or a later run finds it merged (steps 1 and 3), it says who merged it (GitHub's
   `mergedBy`) and notes `PR #n merged into <default> by <login>.` on the bead, once (it reads
   the bead's notes first; unreadable notes get the note anyway). Then the leaving line: at
   `/exit` the launcher removes the worktree once its bead is closed (its close-out, wb-kvx.22),
   and a session started without the launcher runs `end-session <worktree>`.
9. **The bead closes after the merge** (wb-emf). A bead closed before its pull request merged said
   shipped about work that never did: one sat closed for days while its pull request fell 44
   commits behind and conflicted. So a merged report ends with the line to run,
   `close <id> now: bd close <id> --reason=…`, unless the bead is closed already; Claude runs it,
   not wb-ship, since the reason is Claude's to write and the session hook's close-out follows a
   `bd close` it sees in a Bash command. A pull request that isn't merged (green and open, red, or
   conflicting) says to leave the bead in progress until it merges, or, when the bead is closed
   already, warns and names `bd reopen <id>`.
   A space whose repo closes beads through its own script (one that checks the merge, ticks an
   epic's checklist and reports) sets `close_cmd` in spaces.toml (wb-rvq): the merged line is then
   `close <id> now, from <its folder in the worktree>: <close_cmd>`, with `{id}` and `{pr}` filled
   in (a plain replace, so other braces in the template stay). Printed `bd close`, sessions ran
   exactly that and skipped the script. The session hook counts a line running that command on the
   session's bead as a close: the bead is the word where the template has `{id}`, and each word
   before it must match the template's (a path by its name, a word holding `{pr}` anything), so
   `python3 scripts/close.py {id}` and `scripts/close --bead {id}` work too. The command is looked up
   by the space's root, not its label, which two spaces can share. Such a script runs `bd close` out
   of the hook's sight; the hook's usual `bd show` still confirms the bead is closed.

The space's `before_end` is `end-session`'s alone again. wb-ship ran it at merge time because a
merge put the work beyond it; with no merge here, a gate that has to hold before merging belongs
in the repo's required checks. A space with a `before_end` gets a warning saying so on every
report of an unmerged pull request, since `end-session` skips it once the branch is merged.

Exit codes: 0 reported (green and open, merged, or nothing to ship) · 1 refused, red, or a failed
gate · 2 usage · 11 checks or the review still running · 12 conflicts with the default branch.

## The gate and the AI review (wb-kvx.18)

A repo opts in with `.workbench/review.toml` (format in `lib/wb_review.py`): a `gate` command.
**`origin/<default>`'s copy is the one read**, so a branch can't drop its own gate; a file that
doesn't load stops before the push (exit 1). Its `[[guard]]` tables, which once decided which
pull requests waited for the owner, are no longer read: one present gets a warning.

- **Gate, before the push.** A push publishes the branch, so the gate (workbench's:
  `scripts/check-leaks.sh`) runs first, in the worktree; a failure pushes nothing (exit 1). It is
  a fast local check, not merge policy: what must hold before a merge is the repo's required checks.
- **AI review, alongside CI.** Once the pull request is open, a fresh `claude -p` that didn't
  write the change reviews `git diff origin/<default>...HEAD` with `prompts/pr-review.txt`:
  no saved session, no setting sources, `dontAsk`, the Read, Grep and Glob tools only, read rules
  for the worktree and its own folder, and wb-groom's judge environment (the space's
  `claude_config` and `judge_env`). It runs detached, one per commit, in
  `~/.cache/workbench/reviews/<sha>/` (pruned after 30 days), so a run that stops at its deadline
  (exit 11) leaves it going and the next run reads its answer. Past `WB_REVIEW_TIMEOUT` (900s)
  it is stopped. It answers JSON: a summary and findings, each `important` or `nit` (an unknown
  severity counts as important).
- **Posted, unless it names something private.** The review becomes one comment marked
  `<!-- wb-review sha=<sha> -->` (not posted twice for a commit). The pull request is public, so
  the text is first checked against the words check-leaks greps for (`wb-spaces --leak-terms`,
  the user, git's emails; whole words, any case); a hit, or terms that can't be read, posts
  nothing and says where the review is. A review that fails or can't be posted is said, and
  changes nothing else.
- **It decides nothing.** Its findings are reported and posted for whoever merges. Whether the
  review stays a local step or moves into each repo's CI is its own question.

## In the flow

The `work-on-bead` prompt gets a fourth step in a worktree space (`{ship}`, filled by the
launcher only when the space has `worktrees = true`). It says to ship with `wb-ship` under a
10-minute timeout, that a repo with a `review.toml` has the change reviewed, that it never merges
and the session mustn't either, and to report CI, the review, the labels and the link. The work ships when the pull request merges, so the bead closes only once wb-ship says it's merged; until then it stays in progress, its notes naming the pull request. Plain spaces have no branch to
ship, so their prompt is unchanged.

## Not here

Review comments as inline GitHub review threads, release notes or tags
for a space's own project, and draft pull requests.

## Tests

`tests/test_wb_ship.sh` drives it against a real repo with a bare origin and the fake `gh`
(`pr list/create/checks/view`):
- refusals and nothing to ship;
- green: pushed, opened, reported, exit 0, and no `pr merge` on any path;
- the report: labels, review decision, auto-merge, and a pull request merged meanwhile;
- `--yes`, `--ask` and `--method` refused as usage;
- red and cancelled, pending then green, still pending at the deadline;
- checks registering after the grace period, skipped checks;
- GitHub still on the previous head (its green checks don't count), then on HEAD, or unreadable;
- reuse of an open pull request, already merged, a new pull request after a stale or closed one;
- bead notes: the pull request, the merge once (squash and merge commit), never twice;
- the gh account switch, `before_end` not run, a rejected push, and no origin.

`tests/test_wb_ship_review.sh` drives the review step with the fake `claude` and `gh`: the review
posted with the reviewer's flags; no second review or comment for the same commit; an old guarded
path getting no brief and a warning; important findings, a failed or malformed review, a review
naming a private word and an unreadable pull request, all reported and none deciding anything; a
review still running at the deadline and picked up next run; no `review.toml`, a branch's own
`review.toml`, one that doesn't load (nothing pushed); and a failing gate pushing nothing.

`tests/test_handoff.sh` checks the prompt step appears only for worktree spaces.
