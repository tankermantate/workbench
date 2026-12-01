# wb-ship: the steps after the commit

Status: built, November 2026 (wb-kvx.7, vision gap 7); review where the risk is, wb-kvx.18 (gap 14).

## Why

A worktree session ended at the commit. Pushing, opening the pull request, watching CI and
merging were left to the user, or to whatever a space's own instructions told Claude, so every
space did it differently and nothing stopped a merge on red or of a commit nobody approved.
`end-session` already refuses to lose work; `wb-ship` is the step before it.

## What it does

`wb-ship [<worktree>] [--yes=<sha>] [--ask] [--method=merge|squash|rebase] [--wait=<secs>]`, in the
worktree by default:

1. **Refuses** on the default branch, a detached HEAD, uncommitted changes, or no `origin`.
   With every commit already on `origin/<default>`, it says there's nothing to ship (exit 0).
2. **Space**: the worktree space on this repo, picked as `end-session` picks it. Its
   `gh_account` is switched to first, as `new-session` does. That's a switch, not a per-call
   token, because `git push` authenticates through gh's credential helper, which follows the
   active account. Its bead is the one linked to the worktree (`wb-backlog claimed`).
3. **Already merged**: a merged pull request from the branch into the default branch whose
   head is HEAD means it's done (exit 0, with the leaving line below). gh failing to list pull
   requests is a refusal.
4. **Push**: `git push -u origin <branch>`, never forced. A rejected push stops everything.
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
7. **The space's `before_end`** runs once CI is green, before any yes is asked for or acted on.
   It gets `end-session`'s variables (`WB_SHA` = HEAD, `WB_SPACE`, `WB_WORKTREE`, `WB_PROJECT`,
   `WB_SOURCE`, `WB_BRANCH`, `WB_BEAD`) and runs in the worktree's project folder. A failure is
   exit 1 with its output, and nothing is merged. It has to come before the merge: once the
   branch is merged, `end-session` skips `before_end`, so a gate checked only at close-out
   would never run for shipped work.
8. **Merge on a yes, or on green where the risk is low** (see *Review where the risk is*). Red
   never merges, `--yes` or not. On green, for anything not low risk:
   - on a terminal it asks `Merge PR #n into main (…)? [y/N]`;
   - with no terminal (Claude) it prints the owner's-call line and `wb-ship --yes=<sha>`
     (exit 10);
   - `--yes=<sha>` must be a prefix (7+ characters) of HEAD, so a yes can't carry over to
     a later commit.

   The merge is `gh pr merge <n> --<method> --match-head-commit <HEAD>`, so GitHub refuses it
   if the pull request's head moved. The method is `--method`, else the repo's
   `viewerDefaultMergeMethod` when it's allowed, else the only allowed one. Otherwise it
   refuses and asks for `--method`. It never passes `--delete-branch` (gh would switch the
   checkout; `end-session` deletes the branch and recognises squash merges), `--admin` or
   `--auto` (GitHub's auto-merge would wait on the required checks alone, never on the review or the
   gate). GitHub refusing (branch protection,
   conflicts) is exit 1 with gh's reason. A merge is noted on the bead, and it prints
   the leaving line: at `/exit` the launcher removes the worktree once its bead is closed (its
   close-out, wb-kvx.22), and a session started without the launcher runs `end-session <worktree>`.

Exit codes: 0 merged, already merged, or nothing to ship · 1 refused, red, a failed gate, or not
merged by GitHub · 2 usage · 10 green, waiting for a yes · 11 checks or the review still running.

## Review where the risk is (wb-kvx.18)

Owners of solo AI-driven repos merge without reading, so a yes on every pull request adds timing,
not review. Attention goes where the risk is instead. GitHub can't carry this: it won't let the
owner approve their own pull request, its auto-merge waits on required checks alone, the leak
check needs the private config (so it can't run in CI), and an AI review in CI needs a secret.
So it all runs in `wb-ship`, on the Mac, and changes no repo setting.

A repo opts in with `.workbench/review.toml` (format in `lib/wb_review.py`): a `gate` command and
`[[guard]]` groups, each a `risk`, a `check` (what the owner should look at) and `paths` (fnmatch;
`*` crosses folders). **`origin/<default>`'s copy is the one read**, so a branch can't loosen the
rules it is judged by. Without the file every pull request waits for a yes, as before; a file that
doesn't load does the same and says so. workbench's own guards the space's protected areas (lost
work, leaked names, a broken install) and who merges (the file itself, `wb-ship`, the session
rules), with their tests.

- **Gate, before the push.** A push publishes the branch, so the gate (workbench's:
  `scripts/check-leaks.sh`) runs first, in the worktree; a failure pushes nothing (exit 1).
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
  nothing and keeps the pull request waiting.
- **The brief.** A pull request touching a guarded path, or with an important finding, gets a
  block between `<!-- wb-brief -->` markers at the top of its description: one line per risk
  with its files and what to check, and one for the findings. It is rewritten each run and taken
  off once the pull request is low risk again.
- **The merge on green.** No yes is needed when all of these hold: the rules loaded, CI ran and
  passed, `before_end` passed, no guarded path is touched, the review finished with no important
  finding and was posted, and no `--ask`. Otherwise it prints why it waits and asks, as above. A
  merge without a yes is said, and noted on the bead as `merged on its own`, which is what the
  weekly review looks for.

## In the flow

The `work-on-bead` prompt gets a fourth step in a worktree space (`{ship}`, filled by the
launcher only when the space has `worktrees = true`). It says to ship with `wb-ship` under a
10-minute timeout, that a repo with a `review.toml` has low-risk changes reviewed and merged by it,
to report CI and the review, and to run the printed `--yes` only after the owner says yes. Plain spaces have no branch to
ship, so their prompt is unchanged.

## Not here

Review comments as inline GitHub review threads, release notes or tags
for a space's own project, and draft pull requests.

## Tests

`tests/test_wb_ship.sh` drives it against a real repo with a bare origin and the fake `gh`
(`pr list/create/checks/view/merge`, `repo view`):
- refusals and nothing to ship;
- green with no yes (exit 10, no merge), and a yes bound to the SHA;
- red and cancelled, pending then green, still pending at the deadline;
- checks registering after the grace period, skipped checks;
- GitHub still on the previous head (its green checks don't count), then on HEAD, or unreadable;
- reuse of an open pull request, already merged, a new pull request after a stale or closed one;
- merge methods, and GitHub refusing the merge;
- the terminal yes and no;
- `before_end` refusing and passing (with its variables), and not run on red;
- bead notes, the gh account switch, a rejected push, and no origin.

`tests/test_wb_ship_review.sh` drives the review step with the fake `claude` and `gh`: a low-risk
pull request merged unasked with its review posted and the reviewer's flags; no second review or
comment for the same commit; `--ask`; guarded paths waiting with a brief (and merged on a yes);
the brief taken off; important findings, nits, a failed or malformed review, a review naming a
private word; a review still running at the deadline and picked up next run; no CI, no
`review.toml`, a branch's own `review.toml`, one that doesn't load; and a failing gate pushing
nothing.

`tests/test_handoff.sh` checks the prompt step appears only for worktree spaces.
