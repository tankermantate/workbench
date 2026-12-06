# Changelog

What changed for you in each workbench release. Update with `wb-update`.

## Unreleased

- A new session won't start on a bead someone is already building. `new-session` (and the
  launcher) now refuses, before making anything, a bead that is in progress in another worktree
  that still exists, or one an open pull request names (on GitHub), which is how a cloud run
  claims a bead. A space can add its own check with `claim_check` in `spaces.toml`. `--force`
  starts anyway. A claim that fails now stops the session too, instead of only warning.

- Sessions start in Claude Code's auto mode instead of skipping every permission prompt. It's
  nearly as fast: routine reads, edits and test runs go ahead, but risky actions (production
  deploys, force pushes, mass deletes, sending messages) are stopped. A `safe = true` space now
  asks before every action, even if your account's default is auto. Sessions brought back after a
  restart resume in auto mode too, including ones saved before this change.

- Workbench's own pull requests merge themselves once the tests pass (label one `hold` to keep
  it open), and `main` requires the tests check. This is the workbench repo's own setting; your
  spaces' repos are unchanged.

- Re-running `install.sh` (setup, `wb-update`) no longer fails to reload the grooming or snapshot
  agent when one of them is mid-run: it waits for the old agent to be gone (up to 30 seconds)
  before loading the new one, and says how to load it if it's still there.

- `wb-open`'s bead goes only to the tab it opened. A tab you open meanwhile, or one resuming a
  session after a restart, no longer takes the bead or lets it expire. When the new tab doesn't
  start the session, `wb-open` says so, and tells you to run `launch <id>` there, instead of
  reporting success.

- The launcher's `✦ more…` screen is in plain words: New space, All open tabs, Clean up finished
  work, Check my setup, Update workbench and Sync the roadmap page, each saying what it does for
  you rather than which `wb-` command it runs. They run the same commands as before.

- When a session's bead closes, it shows what's ready next the same way every time: the ready
  beads in that bead's epic, then the rest of the space's, each with its full id. Say "open <id>"
  to start one in a new tab. Beads waiting on another are shown as waiting, never offered. Run
  `wb-next` yourself any time.

- New tabs no longer start in a deleted folder with a screenful of `getcwd`/`chdir` errors.
  `end-session` now keeps a worktree while a Claude session is open in it (the launcher removes
  it when that session exits; `--force` still removes it), so a session can't delete the folder
  its own tab, and every tab opened from it, is in. And the launcher moves to `~` when it starts
  in a folder that's gone.

- `wb-open <bead-id>` opens a new Terminal tab already in a session on that bead, and leaves
  the session you're in alone. Say "open acme-a2" to a session and it runs it. `launch <bead-id>`
  starts a session on a bead straight away, with no screens. Both refuse an unknown or closed bead
  before anything opens. Not a clickable link: inside Claude Code, option-click opens only web
  links.

- Carry an idea between a Claude Desktop chat and Claude Code. Its thinking lives in its epic:
  why, decisions, open questions. A chat picks it up (`pick_up_idea`, with what Claude Code
  shipped since) and records what changed before it ends (`write_back_idea`: decisions and
  questions are added, dated, never replacing what a session wrote). A Claude Code session on a
  bead in the epic gets the same thinking when it starts, and is asked to write back at close-out.

- Claude Desktop can start a project: ask a chat to make one and it becomes a space (an idea or a
  tool, as `+ new space` makes them) on the account Desktop is signed in as, in `~/dev` or that
  account's area. The chat names it; workbench picks the folder, and refuses when it can't tell
  which Claude config the account is. Then the chat can file the project's epic straight away.

- Grooming you can trust unattended. A grooming run that fails (an expired Claude login, say)
  posts a macOS notification saying why, instead of waiting for you to open the launcher. The
  launcher counts earlier runs still to review (`groomed Sat · review · 4 earlier unreviewed`).
  `wb-groom apply --proposal N` can apply again a proposal whose write failed, once the cause is
  fixed. `wb-groom undo` reports a restore it can't record in `undone.jsonl` and exits 8,
  instead of a traceback.

- `wb-ship` never merges. It pushes, opens the pull request, waits for CI and reports: the checks,
  and the pull request's labels (a repo's own risk tiers, say), review decision and auto-merge as
  GitHub has them. Merging is GitHub's and the repo's: its required checks, its own auto-merge
  workflow for what it calls low risk, and you on GitHub for the rest, so every merge is on
  GitHub's record with who made it. Gone: `--yes`, `--ask`, `--method` (passing one says so),
  the `before_end` run at merge time (it is `end-session`'s again), and `review.toml`'s
  `[[guard]]` tables (ignored, with a warning). The gate before the push and the AI review stay;
  the review is a comment on the pull request and decides nothing. Exit 10 is gone: green is 0.
  Run `wb-ship` again after a merge and it notes the merge, and who made it, on the bead.

- `new-session` checks that bd in the new worktree uses the space's bead store (`bd where`), so a
  session's bead writes can't land in a store nobody else sees. If bd names another store, or
  can't say, it stops before `on_create` and the claim, keeps the worktree and tells you how to
  remove it (`WB_SKIP_STORE_CHECK=1` skips the check).

- `wb-ship` no longer calls a pull request green on the previous commit's checks. Right after a
  push, GitHub can still show the old head with its passing run; `wb-ship` now waits until GitHub
  has the pushed commit as the head, and only then counts checks (or starts the "no CI" grace).

- Review where the risk is. In a repo whose default branch has `.workbench/review.toml`,
  `wb-ship` runs the file's gate before the push (workbench's is the leak check). While CI runs,
  a fresh read-only Claude session that didn't write the change reviews the pull request, and its
  findings go on the pull request as a comment, unless they name something from your private
  config. A pull request touching a guarded path (anything that could lose work, leak private
  names, break an install, or change who merges), or with an important finding, gets a short
  "what to check" brief at the top and waits for your yes as before. Everything else merges on
  green without one (`--ask` turns that off), and the weekly review lists what merged without you.
  Without the file, nothing changes.
- A new space's first plan starts from the launcher: a space with beads but no plan and no
  grooming runs has `✦ start a plan` on its work screen. It opens the strategy session, which
  drafts the plan from the backlog. You no longer need a first `wb-groom run` to get there.
- A roadmap page you can open anywhere you use Claude, on the web and the phone: your open beads,
  space by space, in a page in your own Claude account. Change a title or priority, add a note or
  a new task there, and it waits on the page until the next sync. `wb-roadmap sync` (or
  `✦ sync roadmap page` under `✦ more…`) starts a Claude Code session that publishes the page the
  first time, applies the waiting changes under the same rules as planning in Desktop, and
  refreshes the page's copy. Sync happens when you ask for it, because only a Claude Code session
  on your Mac can reach the page. If a bead changed on the Mac first, the Mac's version wins and
  the page says so.
- Starting a session in the workbench's own space no longer leaves new commands unlinked: when
  `new-session` fast-forwards the workbench checkout, it re-links its commands
  (`install.sh --no-schedule`), so a command like `wb-ship` is on your PATH right away.
- `+ new space`: start a project from the launcher. The first screen's last row is now
  `✦ more…`, holding `+ new space`, `✦ open tabs` (moved there; the waiting count moved with it),
  `✦ tidy worktrees`, `✦ health check` and `✦ update`. `+ new space` asks what the project is: an
  idea or notes (git and a backlog, no branches) or a tool for you (its own space, a branch per
  task, and a CLAUDE.md saying how work is done there: fast-forward `main` on this Mac, or pull
  requests once there's an `origin`). Then Claude starts in it to shape the project into its
  first epic. `wb-new-space` does the same from any shell.
- Leaving a worktree session cleans up after itself. When Claude exits, the launcher runs
  `end-session --if-merged`: merged work whose bead is closed loses its worktree and branch, with
  no command to type; anything else (a pull request waiting on your yes, uncommitted work, an open
  bead) is kept, with one line saying why. Worktrees whose pull request merges later show on the
  first screen as `✦ N finished worktrees, tidy?`, which runs `wb-tidy`.
- `✦ something new` offers a light spec before filing the bead: two to five done-when checks,
  saved as its acceptance criteria, and a few lines of approach as its design. It's a suggestion:
  say skip, or keep the idea small, and the bead is filed without them. A bead with done-when
  checks no longer shows `shape first` in the picks, and a bead session checks them before closing.
- `wb-ship`: the steps after the commit. In a worktree it pushes the branch, opens the pull
  request (or reuses the open one), waits for CI, and on green merges on a yes, by the repo's
  default method, pinned to the commit CI checked. Claude, running it, stops at green and asks
  you; a worktree session's opening prompt says so.
- `end-session` and `wb-tidy` recognise a branch squash-merged through a pull request. `gh` is
  asked (as the space's `gh_account`) for a merged pull request from the branch into the default
  branch whose head is the worktree's HEAD. When there is one, `wb-tidy` offers the worktree
  (`squash-merged by PR #N`), and `end-session` deletes the branch without `--force`, skipping
  the push check (GitHub may have deleted the remote branch) and `before_end` (the code is already
  on the default branch). Without `gh`, or with a commit beyond the pull request, nothing changes.
- Tell us how it's going: GitHub issue forms for a bug, an idea, and an opt-in "tell us your
  setup" (every question optional, nothing collected otherwise). Links are in the README.
- `wb-setup`: a guided first run. From a fresh clone it checks your tools (offering Homebrew for
  beads, fzf and python), runs `install.sh`, asks about your project folders and writes
  `spaces.toml`, runs `bd init` where you say so, offers a Demo space with sample tasks, adds the
  launcher line to `~/.zshrc`, and ends with `wb-doctor`. Run it again to add projects.
- `wb-doctor`: checks the setup, one line per check, saying how to fix what's wrong.
- The work screen shows what blocks a bead: a blocked bead is marked `⊘` (a claimed one keeps `◐`)
  and ends with `blocked by 4, 1`; its detail pane lists `blocked by:` and `blocks:`. Start here
  no longer picks a bead whose blocker is deferred.

## 0.1 — 2026-11-17

- The first numbered release. From here on, the launcher's first screen says when a newer
  release is out (`workbench X.Y available: wb-update`), and `wb-update` pulls it, re-runs
  `install.sh` and shows what changed. It looks once a day; `update_check = false` under
  `[launcher]` in `spaces.toml` turns that off.
